//
//  RouteGrouping.swift
//  Sardegna
//
//  De bibliotheek gegroepeerd op land en streek, gesorteerd op afstand tot
//  waar je nu bent, met een inklapstand die bewaard blijft.
//

import Foundation
import CoreLocation
import Combine

// MARK: - Wat er gegroepeerd kan worden

public protocol GroupableRoute: Identifiable where ID: Hashable {
    var groupingID: String { get }
    var displayTitle: String { get }
    var displaySubtitle: String? { get }
    var startCoordinate: CLLocationCoordinate2D { get }
    var locality: RouteLocality? { get }
    /// Afstand en tijd voor het regeltje onder de titel; mag nul zijn.
    var routeDistance: CLLocationDistance { get }
}

public extension GroupableRoute {
    var displaySubtitle: String? { nil }
    var routeDistance: CLLocationDistance { 0 }
}

// MARK: - Groepen

public struct RegionGroup<Route: GroupableRoute>: Identifiable {
    public var id: String
    public var name: String
    public var routes: [Route]
    /// Afstand tot de dichtstbijzijnde route in deze streek.
    public var nearest: CLLocationDistance?
}

public struct CountryGroup<Route: GroupableRoute>: Identifiable {
    public var id: String            // landcode
    public var locality: RouteLocality
    public var regions: [RegionGroup<Route>]
    public var nearest: CLLocationDistance?
    public var routeCount: Int { regions.reduce(0) { $0 + $1.routes.count } }
    /// Meer dan één streek? Dan is het tweede niveau zinvol.
    public var showsRegions: Bool { regions.count > 1 }
    public var allRoutes: [Route] { regions.flatMap(\.routes) }
}

// MARK: - Groeperen

public enum RouteGrouper {

    /// `localityFor` mag de eigen `locality` van de route overrulen. Zo kan de
    /// bibliotheek pas opgezochte landen gebruiken zonder dat het routetype
    /// zelf een veld hoeft bij te houden.
    public static func group<Route: GroupableRoute>(
        _ routes: [Route],
        near origin: CLLocationCoordinate2D?,
        localityFor: (Route) -> RouteLocality? = { $0.locality }
    ) -> [CountryGroup<Route>] {

        func distance(_ route: Route) -> CLLocationDistance? {
            guard let origin else { return nil }
            return origin.distance(to: route.startCoordinate)
        }

        let byCountry = Dictionary(grouping: routes) {
            (localityFor($0) ?? .unknown).countryCode
        }

        var groups: [CountryGroup<Route>] = byCountry.map { code, countryRoutes in
            let locality = countryRoutes.compactMap(localityFor).first ?? .unknown

            let byRegion = Dictionary(grouping: countryRoutes) {
                (localityFor($0) ?? .unknown).regionKey
            }

            var regions: [RegionGroup<Route>] = byRegion.map { key, regionRoutes in
                let sorted = sort(regionRoutes, by: distance)
                return RegionGroup(id: "\(code)/\(key)",
                                   name: key,
                                   routes: sorted,
                                   nearest: sorted.compactMap(distance).min())
            }
            regions.sort { rank($0.nearest, $0.name) < rank($1.nearest, $1.name) }

            return CountryGroup(id: code,
                                locality: locality,
                                regions: regions,
                                nearest: regions.compactMap(\.nearest).min())
        }

        groups.sort { a, b in
            // Onbekend altijd onderaan.
            if a.locality.isUnknown != b.locality.isUnknown { return b.locality.isUnknown }
            return rank(a.nearest, a.locality.country) < rank(b.nearest, b.locality.country)
        }
        return groups
    }

    private static func sort<Route: GroupableRoute>(
        _ routes: [Route],
        by distance: (Route) -> CLLocationDistance?
    ) -> [Route] {
        routes.sorted { a, b in
            switch (distance(a), distance(b)) {
            case let (x?, y?) where x != y: return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            }
        }
    }

    /// Sorteersleutel: eerst op afstand, en zonder locatie alfabetisch.
    private static func rank(_ distance: CLLocationDistance?, _ name: String) -> RankKey {
        RankKey(distance: distance ?? .greatestFiniteMagnitude, name: name)
    }

    private struct RankKey: Comparable {
        let distance: CLLocationDistance
        let name: String
        static func < (a: Self, b: Self) -> Bool {
            if a.distance != b.distance { return a.distance < b.distance }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - Inklapstand

@MainActor
public final class CollapseState: ObservableObject {

    /// Handmatig gezet door de gebruiker. Wat hier niet in staat, volgt de
    /// automatische regel.
    @Published private var explicit: [String: Bool] = [:]
    private let defaultsKey: String

    public init(scope: String) {
        self.defaultsKey = "sardegna.collapse.\(scope)"
        if let raw = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Bool] {
            explicit = raw
        }
    }

    /// Ingeklapt? Landen ver weg beginnen dicht, het dichtstbijzijnde land
    /// staat altijd open tenzij je het zelf dichtklapt.
    public func isCollapsed(groupID: String,
                            nearest: CLLocationDistance?,
                            isNearestGroup: Bool) -> Bool {
        if let manual = explicit[groupID] { return manual }
        if isNearestGroup { return false }
        guard let nearest else { return false }
        return nearest > HighlightTuning.autoCollapseDistance
    }

    public func toggle(groupID: String, currentlyCollapsed: Bool) {
        explicit[groupID] = !currentlyCollapsed
        save()
    }

    public func set(_ collapsed: Bool, for groupID: String) {
        explicit[groupID] = collapsed
        save()
    }

    public func collapseAll(_ ids: [String]) {
        for id in ids { explicit[id] = true }
        save()
    }

    public func expandAll(_ ids: [String]) {
        for id in ids { explicit[id] = false }
        save()
    }

    /// Terug naar de automatische regel.
    public func clearManual() {
        explicit.removeAll()
        save()
    }

    private func save() {
        UserDefaults.standard.set(explicit, forKey: defaultsKey)
    }
}
