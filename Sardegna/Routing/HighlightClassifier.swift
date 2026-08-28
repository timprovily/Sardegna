//
//  HighlightClassifier.swift
//  Sardegna
//
//  Zet een lijst punten af tegen een routelijn: waar liggen ze, aan welke
//  kant, en welke rol ligt voor de hand. Puur rekenwerk, geen netwerk.
//

import Foundation
import CoreLocation

public struct HighlightClassifier {

    public let index: PolylineIndex

    public init(polyline: [CLLocationCoordinate2D]) {
        self.index = PolylineIndex(polyline)
    }

    public init(index: PolylineIndex) {
        self.index = index
    }

    // MARK: - Meten

    /// Vult `alongRoute`, `offset` en `side` in. Rollen blijven ongemoeid.
    public func measure(_ highlights: [RouteHighlight]) -> [RouteHighlight] {
        highlights.map { measure($0) }
    }

    public func measure(_ highlight: RouteHighlight) -> RouteHighlight {
        var h = highlight
        if let snap = index.snap(h.location) {
            h.alongRoute = snap.alongRoute
            h.offset = snap.offset
            h.side = snap.side
        } else {
            h.alongRoute = nil
            h.offset = nil
            h.side = nil
        }
        return h
    }

    public func measure(_ candidate: HighlightCandidate) -> HighlightCandidate {
        var c = candidate
        if let snap = index.snap(c.coordinate) {
            c.alongRoute = snap.alongRoute
            c.offset = snap.offset
            c.side = snap.side
        }
        return c
    }

    // MARK: - Rol voorstellen

    public enum Suggestion: Equatable, Sendable {
        /// Ligt aan of vlak langs de lijn: alleen vertellen, route ongemoeid.
        case driveBy
        /// Vraagt een omweg. Moet nog langs de `DetourPlanner`.
        case needsDetourCheck
        /// Ligt te ver buiten de corridor om zonder meer mee te nemen.
        case tooFar(CLLocationDistance)
    }

    public func suggestion(for highlight: RouteHighlight) -> Suggestion {
        guard let offset = highlight.offset else { return .tooFar(.infinity) }
        if offset <= HighlightTuning.visible { return .driveBy }
        if offset <= HighlightTuning.detourCandidateRadius { return .needsDetourCheck }
        return .tooFar(offset)
    }

    /// Eerste doorloop: alles wat binnen de corridor ligt wordt `.driveBy`,
    /// de rest wordt gemarkeerd voor de omwegcontrole. Punten die de gebruiker
    /// heeft vastgezet of handmatig op een rol heeft gezet, blijven staan.
    public func classify(_ highlights: [RouteHighlight],
                         respectingOverrides overrides: [UUID: HighlightRole] = [:]) -> [RouteHighlight] {
        measure(highlights).map { measured in
            var h = measured
            if let forced = overrides[h.id] {
                h.role = forced
                return h
            }
            if h.isPinned && h.role == .waypoint { return h }

            switch suggestion(for: h) {
            case .driveBy:
                h.role = .driveBy
                h.detourCost = nil
                h.spur = nil
                h.placementNote = nil
            case .needsDetourCheck:
                h.role = .detour   // voorlopig; DetourPlanner bevestigt of degradeert
            case .tooFar(let d):
                h.role = h.isPinned ? .detour : .skipped
                h.placementNote = h.isPinned
                    ? nil
                    : String(format: "%.0f km van de route", d / 1000)
            }
            return h
        }
    }

    // MARK: - Volgorde en ontdubbelen

    /// Sorteert op positie langs de route. Ongemeten punten achteraan.
    public static func sortedAlongRoute(_ highlights: [RouteHighlight]) -> [RouteHighlight] {
        highlights.sorted { a, b in
            switch (a.alongRoute, b.alongRoute) {
            case let (x?, y?): return x < y
            case (nil, _?):    return false
            case (_?, nil):    return true
            default:           return a.name < b.name
            }
        }
    }

    /// Gooit dubbelen weg: dicht bij elkaar én met een gelijkende naam.
    public static func deduplicate(_ candidates: [HighlightCandidate],
                                   against existing: [RouteHighlight] = []) -> [HighlightCandidate] {
        var kept: [HighlightCandidate] = []
        for candidate in candidates {
            let clashesWithExisting = existing.contains { e in
                e.location.distance(to: candidate.coordinate) < HighlightTuning.duplicateRadius
                    && namesMatch(e.name, candidate.name)
            }
            if clashesWithExisting { continue }

            let clashesWithKept = kept.contains { k in
                k.coordinate.distance(to: candidate.coordinate) < HighlightTuning.duplicateRadius
                    && namesMatch(k.name, candidate.name)
            }
            if clashesWithKept { continue }

            kept.append(candidate)
        }
        return kept
    }

    private static func namesMatch(_ a: String, _ b: String) -> Bool {
        let na = normalize(a), nb = normalize(b)
        if na == nb { return true }
        return na.contains(nb) || nb.contains(na)
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "[^a-z0-9 ]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
