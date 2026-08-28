import Foundation
import SwiftUI
import Combine
import CoreLocation
import UIKit

/// Holds the services and wires them to each other.
///
/// Everything is created once, here, and handed down through the
/// environment. The engines do not know about SwiftUI and the views do not
/// know about `MKDirections` or `AVSpeechSynthesizer`.
@MainActor
final class AppModel: ObservableObject {

    let settings = AppSettings()
    let routes = RouteStore()
    let speech = SpeechService()
    let location = LocationService()
    let enrichment = EnrichmentService()
    let stories = StoryStore()
    let regionFacts = RegionFactsStore()
    let cloud = CloudRouteService()
    let publishers = PublisherDirectory()
    let intelligence = IntelligenceService()
    let cycleNodes = CycleNodeService()
    let edits = RouteEditStore()

    let tour: TourEngine
    let navigation: NavigationEngine
    let storyWriter: StoryWriter
    let importer: GPXImporter
    let routeBuilder: RouteBuilder

    /// The route being driven right now, or nil when nothing is running.
    @Published private(set) var activeRoute: Route?
    /// The theme actually in force, once "automatic" has been resolved
    /// against the real sun where we know it.
    @Published private(set) var resolvedScheme: ColorScheme = .dark

    private var cancellables: Set<AnyCancellable> = []
    private var themeTimer: Timer?

    init() {
        tour = TourEngine(speech: speech, enrichment: enrichment, stories: stories, settings: settings)
        navigation = NavigationEngine(speech: speech)
        storyWriter = StoryWriter(enrichment: enrichment, store: stories)
        importer = GPXImporter(enrichment: enrichment)
        routeBuilder = RouteBuilder(enrichment: enrichment)

        applySettingsToServices()

        // Settings that services need a copy of, kept in step.
        settings.objectWillChange
            .sink { [weak self] in
                // A tick later, so the setting has actually landed on the
                // object before it is copied out to the services.
                Task { @MainActor in self?.applySettingsToServices() }
            }
            .store(in: &cancellables)

        // Every fix goes to both engines, and to the theme.
        location.updates
            .sink { [weak self] fix in
                Task { @MainActor in self?.handle(fix) }
            }
            .store(in: &cancellables)

        // A better line lands a few seconds after setting off; the tour
        // engine has to reindex its highlights against it.
        navigation.geometryChanged
            .sink { [weak self] geometry in
                Task { @MainActor in self?.tour.setGeometry(geometry.points) }
            }
            .store(in: &cancellables)

        // Skipping a place means you do not want to be sent on the detour
        // towards it either.
        tour.highlightSkipped
            .sink { [weak self] _ in
                Task { @MainActor in self?.rerouteAfterSkip() }
            }
            .store(in: &cancellables)

        refreshTheme()
        themeTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshTheme() }
        }
    }

    private func applySettingsToServices() {
        speech.language = settings.language
        speech.rateMultiplier = settings.speechRate
        speech.playChime = settings.chimeBeforeSpeech
        speech.preferredVoiceIdentifier = settings.voiceIdentifier
        navigation.enabled = settings.turnByTurnEnabled
        AudioSession.shared.applyDucking(settings.duckMusic)
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake && activeRoute != nil
        refreshTheme()
    }

    // ── Theme ─────────────────────────────────────────────────────────

    /// On automatic the app follows the actual sun at your location — dark
    /// between sunset and sunrise — which is what you want in a car: a
    /// bright screen at dusk is genuinely unpleasant to drive with. With no
    /// fix yet it falls back to the phone's own appearance setting.
    func refreshTheme() {
        switch settings.theme {
        case .light: resolvedScheme = .light
        case .dark: resolvedScheme = .dark
        case .auto:
            if let position = location.position {
                resolvedScheme = SunTimes.isDaylight(at: position) ? .light : .dark
            } else {
                resolvedScheme = UITraitCollection.current.userInterfaceStyle == .light ? .light : .dark
            }
        }
    }

    var palette: Palette { Palette.of(resolvedScheme) }

    // ── Driving ───────────────────────────────────────────────────────

    func startDrive(_ route: Route) {
        guard location.isAuthorized else {
            location.requestPermission()
            return
        }
        activeRoute = route
        location.startTracking()
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake

        // The stories start immediately on the coarse line; real roads
        // replace it as soon as MapKit answers.
        tour.start(
            route,
            geometry: route.skeleton,
            position: location.position,
            facts: facts(for: route)
        )

        Task {
            await navigation.load(route)
            if let position = location.position {
                navigation.syncToPosition(position)
            }
        }
    }

    func endDrive() {
        tour.stop()
        navigation.stop()
        location.stopTracking()
        speech.stopAll()
        UIApplication.shared.isIdleTimerDisabled = false
        activeRoute = nil
    }

    private func handle(_ fix: CLLocation) {
        let point = GeoPoint(fix.coordinate)
        if settings.theme == .auto { refreshTheme() }
        guard activeRoute != nil else { return }
        tour.setSpeed(kmh: location.speedKmh)
        tour.handle(position: point)
        navigation.handle(position: point, language: settings.language)
    }

    /// Skipping a place is not the same as silencing one.
    ///
    /// Only a story about a place counts as "I don't want this". Press skip
    /// during a fact, a turn prompt or the Wikipedia afterword and all that
    /// happens is the sound stops — you never silently lose a stop you
    /// actually wanted to see.
    func skip() {
        let source = speech.current?.source
        let isStory = source?.isHighlight ?? false
        let isSilent = source == nil

        speech.skip()
        if isStory || isSilent {
            tour.skipCurrentHighlight()
        }
    }

    /// After a skip, work out a new way to the places you still want.
    /// Deliberately one-off: the shortcut is never written over the stored
    /// route, or it would be imposed on every future drive.
    private func rerouteAfterSkip() {
        guard let route = activeRoute, let position = location.position else { return }
        let remaining = route.highlights
            .filter { !tour.playedIDs.contains($0.id) && !tour.skippedIDs.contains($0.id) }
            .map(\.point)
        var through = remaining
        if let finish = route.finish { through.append(finish) }
        guard !through.isEmpty else { return }

        Task {
            let ok = await navigation.rerouteVia(from: position, points: through)
            if !ok {
                let language = settings.language
                speech.enqueue(
                    SpokenItem(
                        title: language == .nl ? "Overgeslagen" : "Skipped",
                        body: language == .nl
                            ? "Overgeslagen. Zonder bereik kan ik geen nieuwe route berekenen, dus ik houd de bestaande aan."
                            : "Skipped. Without a signal I can't recalculate, so I'll stay on the current route.",
                        source: .system
                    )
                )
            }
        }
    }

    /// Facts follow the route's region. Sardinian trivia is worse than
    /// useless on a cycle route through Friesland, so a route outside the
    /// island gets its own set — and if none has been fetched for that
    /// region, the guide simply stays quiet about the area rather than
    /// saying something wrong.
    func facts(for route: Route) -> [IslandFact] {
        regionFacts.facts(for: route, language: settings.language, bundled: routes.islandFacts)
    }

    // ── Convenience ───────────────────────────────────────────────────

    func string(_ key: StringKey, _ vars: [String: String] = [:]) -> String {
        Strings.text(key, settings.language, vars)
    }

    var language: Language { settings.language }
}
