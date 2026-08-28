//
//  HighlightScheduler.swift
//  Sardegna
//
//  Bepaalt wanneer een punt wordt uitgesproken. Niet op een straal rond het
//  punt — dan ben je er al voorbij voordat je binnen de cirkel komt — maar op
//  hoe ver je langs de route bent gevorderd.
//

import Foundation
import CoreLocation

@MainActor
public final class HighlightScheduler: ObservableObject {

    public struct Announcement: Identifiable, Sendable {
        public var id: UUID { highlight.id }
        public var highlight: RouteHighlight
        /// Zin die vóór het verhaal wordt uitgesproken: "Rechts van je, over
        /// driehonderd meter: Nuraghe Losa."
        public var lead: String
    }

    @Published public private(set) var progress: CLLocationDistance = 0
    @Published public private(set) var lastAnnounced: RouteHighlight?

    private var index: PolylineIndex
    private var pending: [RouteHighlight] = []
    private var spoken: Set<UUID> = []
    private var lastSpokenAlong: CLLocationDistance = -.infinity
    private var taal: String

    public init(polyline: [CLLocationCoordinate2D],
                highlights: [RouteHighlight],
                taal: String = "nl") {
        self.index = PolylineIndex(polyline)
        self.taal = taal
        setHighlights(highlights)
    }

    public func setRoute(polyline: [CLLocationCoordinate2D],
                         highlights: [RouteHighlight]) {
        index = PolylineIndex(polyline)
        setHighlights(highlights)
    }

    public func setHighlights(_ highlights: [RouteHighlight]) {
        pending = HighlightClassifier
            .sortedAlongRoute(highlights.filter { $0.isSpoken && $0.alongRoute != nil })
        spoken.removeAll()
        lastSpokenAlong = -.infinity
    }

    public func setLanguage(_ taal: String) { self.taal = taal }

    /// Reset bij het opnieuw starten van de rit.
    public func restart() {
        spoken.removeAll()
        lastSpokenAlong = -.infinity
        progress = 0
    }

    // MARK: - Voortgang

    /// Roep dit aan bij elke locatie-update. Geeft terug wat er nú uitgesproken
    /// moet worden, of nil.
    public func update(location: CLLocation) -> Announcement? {
        guard let snap = index.snap(location.coordinate) else { return nil }

        // Alleen vooruit tellen; een uitschieter in het GPS-signaal mag de
        // voortgang niet terugzetten.
        if snap.alongRoute > progress || snap.alongRoute < progress - 500 {
            progress = snap.alongRoute
        }

        let speed = max(location.speed, 0)
        let lead = min(max(speed * HighlightTuning.announceLeadTime,
                           HighlightTuning.announceMinimumLead),
                       HighlightTuning.announceMaximumLead)

        for highlight in pending {
            guard let along = highlight.alongRoute else { continue }
            guard !spoken.contains(highlight.id) else { continue }
            // Voorbij? Dan afvinken zonder te vertellen.
            if along < progress - 100 {
                spoken.insert(highlight.id)
                continue
            }
            guard progress >= along - lead else { break }
            // Niet twee punten over elkaar heen.
            guard along - lastSpokenAlong >= HighlightTuning.announceSpacing else { break }

            spoken.insert(highlight.id)
            lastSpokenAlong = along
            lastAnnounced = highlight
            return Announcement(highlight: highlight,
                                lead: leadSentence(for: highlight, at: progress))
        }
        return nil
    }

    // MARK: - Zin

    private func leadSentence(for highlight: RouteHighlight,
                              at progress: CLLocationDistance) -> String {
        let remaining = max(0, (highlight.alongRoute ?? progress) - progress)
        let side = highlight.side ?? .ahead
        let distance = spokenDistance(remaining)

        if taal == "nl" {
            switch side {
            case .ahead:
                return remaining < 120
                    ? "Recht vooruit: \(highlight.name)."
                    : "Over \(distance), recht vooruit: \(highlight.name)."
            case .left, .right:
                return remaining < 120
                    ? "\(side.spoken("nl").capitalized) van je: \(highlight.name)."
                    : "Over \(distance), \(side.spoken("nl")) van je: \(highlight.name)."
            }
        } else {
            switch side {
            case .ahead:
                return remaining < 120
                    ? "Straight ahead: \(highlight.name)."
                    : "In \(distance), straight ahead: \(highlight.name)."
            case .left, .right:
                return remaining < 120
                    ? "\(side.spoken("en").capitalized): \(highlight.name)."
                    : "In \(distance), \(side.spoken("en")): \(highlight.name)."
            }
        }
    }

    /// Ronde getallen: "driehonderd meter" leest prettiger dan "287 meter".
    private func spokenDistance(_ meters: CLLocationDistance) -> String {
        if meters >= 1_000 {
            let km = (meters / 1_000).rounded(.toNearestOrEven)
            return taal == "nl" ? "\(Int(km)) kilometer" : "\(Int(km)) kilometres"
        }
        let rounded = Int((meters / 50).rounded()) * 50
        return taal == "nl" ? "\(max(rounded, 50)) meter" : "\(max(rounded, 50)) metres"
    }
}
