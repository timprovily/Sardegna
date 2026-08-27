import Foundation
import Combine

/// What the guide says about the road, as opposed to `TourEngine`, which
/// decides what it says about the place.
///
/// The announcement rules are carried over from the web version unchanged,
/// because they were the answer to a real complaint — the guide rattled on.
/// Two announcements per turn rather than three; no advance warning when
/// the previous manoeuvre was close behind; a minimum gap between any two
/// instructions; and the early warning waits politely for a story to finish
/// while the close one cuts straight in.
@MainActor
final class NavigationEngine: ObservableObject {

    /// Beyond this you are not "off the route", you are on your way to it.
    private let notStartedMetres = 2_500.0
    /// To count as genuinely on the route — and therefore to have covered
    /// the part behind you — you have to be near enough that no other road
    /// could plausibly be the one you are on.
    private let onLineMetres = 600.0
    private let arriveThresholdMetres = 25.0
    private let offRoutePersist: TimeInterval = 12

    @Published private(set) var geometry = RouteGeometry.skeleton([])
    @Published private(set) var currentStep: ManeuverStep?
    @Published private(set) var distanceToStep: Double?
    @Published private(set) var offRouteMetres: Double = 0
    @Published private(set) var isRerouting = false
    /// True while guiding you to the start of the route rather than along
    /// it. The route's own line waits untouched until you arrive.
    @Published private(set) var approaching = false

    var enabled = true

    private let speech: SpeechService
    private var route: Route?
    private var mode: TravelMode = .car
    private var style: RouteStyle?

    private var stepIndices: [Int] = []
    private var currentStepIndex = 0
    private var announced: Set<String> = []
    private var lastAnnouncementAt = Date.distantPast
    private var offRouteSince: Date?
    /// The furthest along the line you have genuinely been. Only ever moves
    /// forward, and only counts when you were close to the line.
    private var maxReachedIndex = 0

    /// The route's own line, parked here while an approach leg is running.
    private var baseGeometry: RouteGeometry?

    /// Fires whenever the line changes, so the tour engine can reindex its
    /// highlights and the map can redraw.
    let geometryChanged = PassthroughSubject<RouteGeometry, Never>()

    init(speech: SpeechService) {
        self.speech = speech
    }

    // ── Loading ───────────────────────────────────────────────────────

    /// Draws the coarse line straight away, then replaces it with real
    /// roads as soon as MapKit answers. Routing usually lands within a few
    /// seconds of setting off; until then the map is not empty and the
    /// stories already work.
    func load(_ route: Route) async {
        self.route = route
        self.mode = route.mode
        self.style = route.routeStyle
        currentStepIndex = 0
        announced.removeAll()
        offRouteSince = nil
        maxReachedIndex = 0
        approaching = false
        baseGeometry = nil

        apply(.skeleton(route.skeleton))

        let planned = await RoutePlanner.shared.geometry(for: route)
        // The user may have ended the drive while we were waiting.
        guard self.route?.id == route.id else { return }
        apply(planned)
        baseGeometry = planned
    }

    private func apply(_ newGeometry: RouteGeometry) {
        geometry = newGeometry
        stepIndices = newGeometry.steps.map {
            Geo.nearestIndex($0.point, newGeometry.points).index
        }
        currentStep = newGeometry.steps.first
        geometryChanged.send(newGeometry)
    }

    func stop() {
        route = nil
        currentStep = nil
        distanceToStep = nil
        geometry = .skeleton([])
    }

    // ── Joining partway ───────────────────────────────────────────────

    /// Skips forward to the manoeuvre you are actually approaching.
    ///
    /// Starting at step zero when you joined the route halfway means being
    /// told to turn left at a junction thirty kilometres behind you, and
    /// then silence until the route happens to catch up.
    func syncToPosition(_ position: GeoPoint) {
        guard !geometry.steps.isEmpty, geometry.points.count > 1 else { return }
        let (index, distance) = Geo.nearestIndex(position, geometry.points)
        // Too far off to say anything sensible about which turn is next —
        // leave it at the start and let rerouting handle it.
        guard distance <= 3_000 else { return }

        if distance <= onLineMetres {
            maxReachedIndex = max(maxReachedIndex, index)
        }

        let next = stepIndices.firstIndex { $0 >= index } ?? (geometry.steps.count - 1)
        currentStepIndex = max(0, next)
        currentStep = geometry.steps[safe: currentStepIndex]
        announced.removeAll()
    }

    // ── Per-fix work ──────────────────────────────────────────────────

    func handle(position: GeoPoint, language: Language) {
        // Reaching the start hands guidance back to the route itself.
        if approaching, let start = route?.start,
           Geo.distance(position, start) < 250 {
            finishApproach(language)
        }

        guard enabled, !geometry.steps.isEmpty else {
            trackOffRoute(position, language)
            return
        }
        guard let step = geometry.steps[safe: currentStepIndex] else { return }

        let distance = Geo.distance(position, step.point)
        distanceToStep = distance
        currentStep = step

        let thresholds = mode.announceThresholds
        for threshold in thresholds {
            let key = "\(currentStepIndex):\(Int(threshold))"
            guard distance <= threshold, !announced.contains(key) else { continue }

            let isImmediate = threshold == thresholds.last

            if !isImmediate {
                // Bends coming thick and fast: skip the heads-up entirely
                // rather than talking over the previous one.
                if step.gapFromPrevious < mode.minGapForAdvance {
                    announced.insert(key)
                    continue
                }
                // Still inside the quiet window. Leave the key unmarked so
                // it can be reconsidered on the next fix.
                if Date().timeIntervalSince(lastAnnouncementAt) < mode.cooldown { continue }
            }

            announced.insert(key)
            announce(step, at: distance <= arriveThresholdMetres ? nil : threshold, language: language)
        }

        if distance <= arriveThresholdMetres {
            currentStepIndex = min(currentStepIndex + 1, geometry.steps.count - 1)
            currentStep = geometry.steps[safe: currentStepIndex]
        }

        trackOffRoute(position, language)
    }

    private func announce(_ step: ManeuverStep, at threshold: Double?, language: Language) {
        let sentence = step.spokenSentence(language)
        let body: String
        if let threshold {
            body = distancePrefix(threshold, language) + lowercasedFirst(sentence)
        } else {
            body = (language == .nl ? "Nu " : "Now ") + lowercasedFirst(sentence)
        }

        lastAnnouncementAt = Date()
        let item = SpokenItem(
            title: language == .nl ? "Navigatie" : "Navigation",
            body: body,
            source: .navigation
        )

        // The early warning can wait its turn: cutting a story in half for
        // a junction you will not reach for twenty seconds is worse than
        // hearing about it a moment later. Anything closer takes priority
        // immediately — you need that one before the junction, not after.
        let canWait = threshold != nil && threshold == mode.announceThresholds.first
        if canWait && speech.isSpeaking {
            speech.enqueue(item)
        } else {
            speech.speakNow(item)
        }
    }

    private func distancePrefix(_ metres: Double, _ language: Language) -> String {
        if metres >= 1000 {
            let km = (metres / 1000)
            let text = String(format: "%.1f", km).replacingOccurrences(
                of: ".", with: language == .nl ? "," : "."
            )
            return language == .nl ? "Over \(text) kilometer, " : "In \(text) kilometres, "
        }
        let rounded = Int((metres / 10).rounded()) * 10
        return language == .nl ? "Over \(rounded) meter, " : "In \(rounded) metres, "
    }

    private func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.lowercased() + text.dropFirst()
    }

    // ── Off route ─────────────────────────────────────────────────────

    private func trackOffRoute(_ position: GeoPoint, _ language: Language) {
        // The coarse waypoint skeleton cuts corners by hundreds of metres,
        // so measuring against it would announce "you're off the route"
        // while you are driving straight down the middle of it. Wait for
        // the real roads, which land a few seconds after setting off.
        guard geometry.quality == .routed else {
            offRouteMetres = 0
            offRouteSince = nil
            return
        }

        let distance = Geo.distanceToPolyline(position, geometry.points)
        offRouteMetres = distance

        if distance <= onLineMetres, geometry.points.count > 1 {
            maxReachedIndex = max(maxReachedIndex, Geo.nearestIndex(position, geometry.points).index)
        }

        guard distance > mode.offRouteThreshold else {
            offRouteSince = nil
            return
        }

        if offRouteSince == nil { offRouteSince = Date() }
        guard let since = offRouteSince,
              Date().timeIntervalSince(since) > offRoutePersist,
              !isRerouting
        else { return }

        offRouteSince = nil
        let notStarted = !approaching && distance > notStartedMetres
        speech.speakNow(
            SpokenItem(
                title: language == .nl ? "Herberekenen" : "Recalculating",
                body: notStarted
                    ? (language == .nl
                        ? "Je bent nog niet op de route. Ik breng je eerst naar het startpunt."
                        : "You're not on the route yet. Taking you to the start first.")
                    : (language == .nl
                        ? "Je bent van de route af. Ik bereken een nieuwe route."
                        : "You're off the route. Recalculating."),
                source: .navigation
            )
        )
        Task { await reroute(from: position) }
    }

    /// Recalculates, and decides first whether you are off the route or
    /// simply not on it yet.
    ///
    /// Those are different problems and they need different answers.
    /// Merging the drive to the start into one long line looks tidy but
    /// breaks badly on exactly the routes people reverse: from Olbia, the
    /// quickest way to Santa Maria Navarrese *is* the SS125, so the
    /// combined line runs south down the road and then north back up it. A
    /// line that doubles over itself has two nearby points for every
    /// position, and progress snaps to whichever is marginally closer.
    ///
    /// So getting to the start is its own leg.
    private func reroute(from origin: GeoPoint) async {
        guard let route, !isRerouting else { return }
        isRerouting = true
        defer { isRerouting = false }

        let routeLine = (baseGeometry?.points.count ?? 0) > 1
            ? baseGeometry!.points
            : geometry.points
        let notStarted = maxReachedIndex == 0
            && Geo.distanceToPolyline(origin, routeLine) > notStartedMetres

        if notStarted || approaching {
            await approachStart(from: origin, route: route)
            return
        }

        let remaining = waypointsAhead(from: origin, route: route)
        guard let detour = await RoutePlanner.shared.detour(
            from: origin, through: remaining, mode: mode, style: style
        ) else { return }

        applyRerouted(detour)
        baseGeometry = detour
    }

    /// Routes from where you are, through the points you still want, to the
    /// finish. Used when a highlight is skipped: there is no sense steering
    /// you down a detour towards something you have just said you do not
    /// want to see.
    func rerouteVia(from origin: GeoPoint, points: [GeoPoint]) async -> Bool {
        guard !points.isEmpty else { return false }
        isRerouting = true
        defer { isRerouting = false }

        guard let detour = await RoutePlanner.shared.detour(
            from: origin, through: points, mode: mode, style: style
        ) else { return false }

        applyRerouted(detour)
        return true
    }

    private func applyRerouted(_ newGeometry: RouteGeometry) {
        // A rerouted line always starts where you are standing, so progress
        // along it begins at zero. Carrying the old number over is
        // meaningless — index 800 on the previous line points somewhere
        // else entirely on this one.
        currentStepIndex = 0
        announced.removeAll()
        offRouteSince = nil
        maxReachedIndex = 0
        apply(newGeometry)
    }

    private func approachStart(from origin: GeoPoint, route: Route) async {
        guard let start = route.start else { return }
        // Getting to the start is not part of the scenic route, so it is
        // routed plainly — nobody wants the pretty way to the petrol
        // station they are already late for.
        guard let leg = await RoutePlanner.shared.detour(
            from: origin, through: [start], mode: mode
        ) else { return }

        if !approaching { baseGeometry = geometry }
        approaching = true
        applyRerouted(leg)
    }

    private func finishApproach(_ language: Language) {
        guard approaching, let base = baseGeometry else { return }
        approaching = false
        applyRerouted(base)
        speech.speakNow(
            SpokenItem(
                title: language == .nl ? "Startpunt" : "Start",
                body: language == .nl
                    ? "Je bent bij het startpunt. De route begint hier."
                    : "You've reached the start. The route begins here.",
                source: .navigation
            )
        )
    }

    /// The route points you still have to cover.
    ///
    /// Far enough off the line and the honest reading is that you have not
    /// begun yet — you are driving to the start — so the whole route counts
    /// as remaining. Closer in, only what lies beyond your current position
    /// does.
    private func waypointsAhead(from origin: GeoPoint, route: Route) -> [GeoPoint] {
        let all = route.waypoints
        guard geometry.points.count > 1 else { return all }
        if Geo.distanceToPolyline(origin, geometry.points) > notStartedMetres { return all }

        let here = maxReachedIndex
        let ahead = all.filter { Geo.nearestIndex($0, geometry.points).index > here }
        // Always finish where the route finishes.
        if ahead.isEmpty, let last = all.last { return [last] }
        return ahead
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
