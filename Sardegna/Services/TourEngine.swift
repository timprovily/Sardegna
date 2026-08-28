import Foundation
import Combine

/// Decides what the guide says about the island, as opposed to
/// `NavigationEngine`, which decides what it says about the road.
///
/// The rules are the ones the web version settled on: a highlight you drive
/// into always gets told, nothing interrupts a story once it starts except
/// a turn prompt, and a fact fills a long silence only while you are
/// actually moving.
@MainActor
final class TourEngine: ObservableObject {

    /// How close to the route you must be for "joining partway" to make
    /// sense. Deliberately tight: three kilometres was loose enough that
    /// starting a reversed route from a hotel near the finish wrote off
    /// every story on it.
    private let joinCorridorMetres = 1_000.0
    /// Slack in vertices, so a highlight right where you are standing is
    /// not written off as already passed.
    private let joinToleranceVertices = 2
    private let idleCheckInterval: TimeInterval = 20

    @Published private(set) var isRunning = false
    @Published private(set) var nextHighlight: Highlight?
    @Published private(set) var distanceToNext: Double?
    @Published private(set) var playedIDs: Set<String> = []
    @Published private(set) var skippedIDs: Set<String> = []
    /// The place the guide is talking about right now, so the drive screen
    /// can show its picture.
    @Published private(set) var speakingAbout: Highlight?

    private let speech: SpeechService
    private let enrichment: EnrichmentService
    private let stories: StoryStore
    private let settings: AppSettings

    private var route: Route?
    private var mode: TravelMode = .car
    private var line: [GeoPoint] = []
    /// Where each highlight sits along the route line, so we can tell
    /// "already behind me" from "still to come".
    private var highlightIndex: [String: Int] = [:]
    /// Where each place sits along the line, and on which side it passes.
    /// Recomputed with the index, because both depend on the same line.
    private var placements: [String: Placement] = [:]
    /// Distance travelled to reach each vertex, so \"how far along am I\"
    /// is a number in metres rather than a vertex count.
    private var cumulative: [Double] = []
    private var progressIndex = 0
    private var progressMetres: Double = 0
    private var facts: [IslandFact] = []
    private var usedFactIDs: Set<String> = []
    private var lastSpeechEndedAt = Date()
    private var lastSpeedKmh: Double = 0
    private var lastPosition: GeoPoint?
    private var needsJoin = false
    private var idleTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    /// Fires when a highlight is deliberately skipped, so the drive screen
    /// can go and find a quicker way onward.
    let highlightSkipped = PassthroughSubject<Highlight, Never>()

    init(speech: SpeechService,
         enrichment: EnrichmentService,
         stories: StoryStore,
         settings: AppSettings) {
        self.speech = speech
        self.enrichment = enrichment
        self.stories = stories
        self.settings = settings

        speech.itemFinished
            .sink { [weak self] in
                Task { @MainActor in
                    self?.lastSpeechEndedAt = Date()
                    self?.speakingAbout = nil
                }
            }
            .store(in: &cancellables)

        speech.itemStarted
            .sink { [weak self] item in
                Task { @MainActor in
                    guard let self else { return }
                    guard let id = item.source.highlightID else {
                        self.speakingAbout = nil
                        return
                    }
                    self.speakingAbout = self.route?.highlights.first { $0.id == id }
                }
            }
            .store(in: &cancellables)
    }

    // ── Starting ──────────────────────────────────────────────────────

    struct JoinResult {
        var midRoute = false
        var skipped = 0
    }

    @discardableResult
    func start(_ route: Route, geometry: [GeoPoint], position: GeoPoint?, facts: [IslandFact]) -> JoinResult {
        self.route = route
        self.mode = route.mode
        self.facts = facts
        playedIDs = []
        skippedIDs = []
        usedFactIDs = []
        isRunning = true
        lastSpeechEndedAt = Date()

        line = geometry.count > 1 ? geometry : route.waypoints
        reindexHighlights()

        let language = settings.language
        let joined = join(at: position)

        var opening: String
        if joined.midRoute {
            // You did not start at the beginning, so do not pretend
            // otherwise.
            let remaining = route.highlights.count - joined.skipped
            if language == .nl {
                opening = "Je pakt \(route.name.nl) op onderweg. \(joined.skipped) \(joined.skipped == 1 ? "plek ligt" : "plekken liggen") al achter je; er \(remaining == 1 ? "komt" : "komen") er nog \(remaining)."
            } else {
                opening = "Joining \(route.name.en) partway. \(joined.skipped) \(joined.skipped == 1 ? "place is" : "places are") already behind you; \(remaining) still \(remaining == 1 ? "lies" : "lie") ahead."
            }
        } else {
            opening = language == .nl
                ? "Route gestart: \(route.name.nl). \(route.summary.nl)"
                : "Route started: \(route.name.en). \(route.summary.en)"
        }

        if route.isReversed {
            // Links and rechts are corrected automatically; the opening and
            // closing lines of each story are not, and pretending otherwise
            // would be worse than admitting it.
            opening += language == .nl
                ? " Je rijdt deze route omgekeerd. Links en rechts worden meegedraaid, maar sommige verhalen zijn geschreven vanuit de andere richting, dus af en toe klopt een begin of een slot niet helemaal."
                : " You're driving this route in reverse. Left and right are corrected, but some stories were written for the other direction, so an opening or closing line may not quite fit."
        }

        speech.speakNow(SpokenItem(title: route.name[language], body: opening, source: .system))

        // If there was no fix yet, do the same work on the first one that
        // arrives rather than assuming you are at the start line.
        needsJoin = (position == nil)
        if let position { recomputeNext(from: position) }

        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: idleCheckInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.considerFact() }
        }

        return joined
    }

    func stop() {
        isRunning = false
        idleTimer?.invalidate()
        idleTimer = nil
        speech.stopAll()
        route = nil
        nextHighlight = nil
        distanceToNext = nil
        speakingAbout = nil
    }

    /// Swaps in a better route line mid-drive.
    ///
    /// Routing usually lands a few seconds after you set off, replacing the
    /// coarse skeleton with real roads. Everything positional is derived
    /// from that line, so it all has to be recomputed — assigning the new
    /// geometry alone would leave every highlight pointing at a vertex
    /// number from the old one.
    func setGeometry(_ newLine: [GeoPoint]) {
        guard newLine.count > 1, route != nil else { return }
        // Remember where we were in real terms before the indices change.
        let wasAt: GeoPoint? = (line.count > 1 && progressIndex > 0)
            ? line[min(progressIndex, line.count - 1)]
            : nil

        line = newLine
        reindexHighlights()
        progressIndex = wasAt.map { Geo.nearestIndex($0, newLine).index } ?? 0
    }

    private func reindexHighlights() {
        highlightIndex.removeAll()
        guard let route else { return }
        for highlight in route.highlights {
            highlightIndex[highlight.id] = Geo.nearestIndex(highlight.point, line).index
        }
        cumulative = RouteShaper.cumulative(line)
        placements = RouteShaper.measure(route.highlights, along: line)
    }

    /// Distance along the route at a vertex.
    private func metres(atVertex index: Int) -> Double {
        guard !cumulative.isEmpty else { return 0 }
        return cumulative[min(max(index, 0), cumulative.count - 1)]
    }

    /// How far ahead to start talking.
    ///
    /// The old rule was a radius around the place, which fires when you are
    /// already alongside it — by the time you are within three hundred
    /// metres of a headland you have passed the turning. Leading on
    /// progress instead means the story starts twenty-five seconds of
    /// driving out, whatever that distance happens to be at this speed.
    private var announceLead: Double {
        let metresPerSecond = lastSpeedKmh / 3.6
        return min(
            max(metresPerSecond * Tuning.announceLeadSeconds, Tuning.announceMinimumLead),
            Tuning.announceMaximumLead
        )
    }

    /// Which side of the car a place passes on, in the app\'s language.
    /// Comes out of the geometry, so a reversed route needs no correcting.
    func side(of highlight: Highlight) -> RoadSide? {
        placements[highlight.id]?.side
    }

    /// Figures out where on the route you currently are and writes off
    /// everything behind you.
    ///
    /// Without this, joining a route halfway means the guide sits waiting
    /// for a highlight you passed twenty minutes ago, and stays silent the
    /// whole way.
    @discardableResult
    private func join(at position: GeoPoint?) -> JoinResult {
        guard let route, let position, line.count > 1 else {
            progressIndex = 0
            return JoinResult()
        }

        let (index, distance) = Geo.nearestIndex(position, line)
        // If you are nowhere near the route, do not skip anything — you are
        // presumably driving to the start.
        guard distance <= joinCorridorMetres else {
            progressIndex = 0
            return JoinResult()
        }

        progressIndex = index

        var skipped = 0
        for highlight in route.highlights {
            let at = highlightIndex[highlight.id] ?? 0
            if at + joinToleranceVertices < index {
                skippedIDs.insert(highlight.id)
                skipped += 1
            }
        }

        let fraction = Double(index) / Double(line.count - 1)
        return JoinResult(midRoute: fraction > 0.02 && skipped > 0, skipped: skipped)
    }

    // ── Per-fix work ──────────────────────────────────────────────────

    func handle(position: GeoPoint) {
        guard isRunning, let route else { return }
        lastPosition = position
        let language = settings.language

        // First fix after starting: work out where we joined before
        // deciding anything is due, otherwise every highlight behind us
        // fires at once.
        if needsJoin {
            needsJoin = false
            let joined = join(at: position)
            if joined.midRoute {
                let remaining = route.highlights.count - joined.skipped
                let body: String = language == .nl
                    ? "Je zit al op de route. \(joined.skipped) \(joined.skipped == 1 ? "plek ligt" : "plekken liggen") achter je; er \(remaining == 1 ? "komt" : "komen") er nog \(remaining)."
                    : "You're already on the route. \(joined.skipped) \(joined.skipped == 1 ? "place is" : "places are") behind you; \(remaining) still to come."
                speech.enqueue(SpokenItem(title: route.name[language], body: body, source: .system))
            }
            recomputeNext(from: position)
            return
        }

        // How far along the route we now are, and how far off it.
        if line.count > 1 {
            let index = Geo.nearestIndex(position, line).index
            // Only ever move forwards. A GPS wobble near a hairpin can snap
            // to a vertex from the other side of the bend; letting that
            // rewind progress would replay stories you already heard.
            if index > progressIndex { progressIndex = index }
            progressMetres = metres(atVertex: progressIndex)
        }
        let offRoute = line.count > 1 ? Geo.distanceToPolyline(position, line) : 0

        let pending = route.highlights.filter {
            !playedIDs.contains($0.id) && !skippedIDs.contains($0.id)
        }

        // Two independent reasons to tell a story:
        //  1. you came close to the place itself, or
        //  2. you have driven past its point on the route while still
        //     following that route. The second is what rescues the case
        //     where you are a few hundred metres off, or took a slightly
        //     different line through a village.
        // Three independent reasons to tell a story:
        //  1. you are within reach of the place itself,
        //  2. you are close enough along the route that it is coming up —
        //     this is the one that gets a headland told before the turning
        //     rather than after it, and
        //  3. you have driven past its point while still on the route,
        //     which rescues the case where you took a slightly different
        //     line through a village.
        let lead = announceLead
        let due = pending.filter { highlight in
            let straightLine = Geo.distance(position, highlight.point)
            let at = highlightIndex[highlight.id] ?? 0
            let near = straightLine <= highlight.radius
            let onRoute = offRoute <= mode.storyCorridor
            let approaching = onRoute
                && progressMetres >= metres(atVertex: at) - lead
            let passed = progressIndex >= at && onRoute
            return near || approaching || passed
        }
        .sorted { (highlightIndex[$0.id] ?? 0) < (highlightIndex[$1.id] ?? 0) }

        // Queue everything that has become due, in route order. Normally
        // that is one; after a tunnel or a signal gap it can be a couple,
        // and they play back to back rather than being lost.
        for highlight in due {
            playedIDs.insert(highlight.id)
            speech.enqueue(item(for: highlight, language))
            scheduleEnrichment(for: highlight)
        }

        recomputeNext(from: position)
    }

    /// The drive screen feeds speed in separately, since the location
    /// service owns it.
    func setSpeed(kmh: Double) {
        lastSpeedKmh = kmh
    }

    private func recomputeNext(from position: GeoPoint) {
        guard let route else { return }
        let remaining = route.highlights.filter {
            !playedIDs.contains($0.id) && !skippedIDs.contains($0.id)
        }
        guard !remaining.isEmpty else {
            nextHighlight = nil
            distanceToNext = nil
            return
        }
        let closest = remaining
            .map { ($0, Geo.distance(position, $0.point)) }
            .min { $0.1 < $1.1 }
        nextHighlight = closest?.0
        distanceToNext = closest?.1
    }

    // ── Speaking ──────────────────────────────────────────────────────

    private func item(for highlight: Highlight, _ language: Language) -> SpokenItem {
        SpokenItem(
            title: highlight.name[language],
            body: lead(for: highlight, language) + script(for: highlight),
            source: .highlight(highlight.id)
        )
    }

    /// \"Rechts van je, over driehonderd meter: Nuraghe Losa.\"
    ///
    /// Only for places that are actually off to one side. Something you
    /// drive straight through needs no pointing at, and saying \"straight
    /// ahead\" every time would wear thin within an hour.
    private func lead(for highlight: Highlight, _ language: Language) -> String {
        guard let placement = placements[highlight.id],
              placement.side != .ahead,
              placement.offRouteMetres > Tuning.roadside
        else { return "" }

        let remaining = max(0, placement.alongMetres - progressMetres)
        let name = highlight.name[language]
        let side = placement.side.spoken(language)

        guard remaining > 120 else {
            return language == .nl ? "\(side.capitalized) van je: \(name). "
                                   : "\(side.capitalized): \(name). "
        }
        let distance = spokenDistance(remaining, language)
        return language == .nl
            ? "Over \(distance), \(side) van je: \(name). "
            : "In \(distance), \(side): \(name). "
    }

    /// Round numbers. \"Driehonderd meter\" reads better at speed than
    /// \"tweehonderdzevenentachtig meter\".
    private func spokenDistance(_ metres: Double, _ language: Language) -> String {
        if metres >= 1_000 {
            let km = Int((metres / 1_000).rounded())
            return language == .nl ? "\(km) kilometer" : "\(km) kilometres"
        }
        let rounded = max(50, Int((metres / 50).rounded()) * 50)
        return language == .nl ? "\(rounded) meter" : "\(rounded) metres"
    }

    /// The text to speak for a place: the long version if one has been
    /// written, otherwise the hand-written one that ships with the app.
    func script(for highlight: Highlight) -> String {
        let language = settings.language
        // Long stories are written per place, not per direction, so a
        // reversed route looks them up under the original id.
        let expanded = route.flatMap {
            stories.story(routeID: $0.storyKeyID, highlightID: highlight.id, language: language)
        }
        let text = expanded ?? highlight.script[language]
        return route?.isReversed == true ? Reverse.flipDirections(text, language) : text
    }

    func playNow(_ highlight: Highlight) {
        let language = settings.language
        speech.enqueue(item(for: highlight, language))
        playedIDs.insert(highlight.id)
        scheduleEnrichment(for: highlight)
    }

    /// Writes off a highlight on purpose.
    ///
    /// Returns the one that was dropped, so the caller can go and find a
    /// quicker way onward. If a story is playing, that is the one you mean;
    /// otherwise it is the one coming up.
    @discardableResult
    func skipCurrentHighlight() -> Highlight? {
        guard let route else { return nil }

        var target: Highlight?
        if let id = speech.current?.source.highlightID {
            target = route.highlights.first { $0.id == id }
        }
        if target == nil { target = nextHighlight }
        guard let target else { return nil }

        skippedIDs.insert(target.id)
        playedIDs.remove(target.id)
        if let lastPosition { recomputeNext(from: lastPosition) }
        highlightSkipped.send(target)
        return target
    }

    func speakRandomFact() {
        guard let fact = pickFact() else { return }
        usedFactIDs.insert(fact.id)
        let language = settings.language
        let region = route?.region[language] ?? (language == .nl ? "deze streek" : "this region")
        let title = language == .nl ? "Weetje over \(region)" : "About \(region)"
        speech.enqueue(SpokenItem(title: title, body: fact.text[language], source: .fact(fact.id)))
    }

    private func considerFact() {
        guard isRunning, settings.factsEnabled, !speech.isSpeaking else { return }
        guard lastSpeedKmh >= mode.movingThresholdKmh else { return }

        let silence = Date().timeIntervalSince(lastSpeechEndedAt)
        let minutes = min(settings.factInterval, mode.factInterval)
        guard silence >= Double(minutes) * 60 else { return }

        // Do not fill a gap that is about to close on its own.
        if let next = nextHighlight, let distance = distanceToNext,
           distance < next.radius * 1.6 { return }

        speakRandomFact()
    }

    private func pickFact() -> IslandFact? {
        guard !facts.isEmpty else { return nil }
        let unused = facts.filter { !usedFactIDs.contains($0.id) }
        if unused.isEmpty {
            usedFactIDs.removeAll()
            return facts.randomElement()
        }
        return unused.randomElement()
    }

    private func scheduleEnrichment(for highlight: Highlight) {
        guard settings.onlineExtras, let wikipedia = highlight.wikipedia else { return }
        // The whole point of the afterword is that it adds something the
        // script did not say. When the script came from Wikipedia in the
        // first place — every imported and every generated route — it adds
        // nothing, and you hear the same paragraph twice.
        guard !highlight.scriptAlreadyFromWikipedia else { return }
        let language = settings.language
        let title = wikipedia[language]

        let service = enrichment
        Task { [weak self] in
            guard let extract = await service.extract(title: title, language: language) else { return }
            guard let self, self.isRunning else { return }
            let lead = language == .nl ? "Nog iets over " : "One more thing about "
            self.speech.enqueue(
                SpokenItem(
                    title: "\(highlight.name[language]) — Wikipedia",
                    body: "\(lead)\(highlight.name[language]). \(extract)",
                    // Deliberately not `.highlight` — this plays after you
                    // have already been told about the place, so silencing
                    // it must not be read as "skip this stop".
                    source: .enrichment(highlight.id)
                )
            )
        }
    }
}
