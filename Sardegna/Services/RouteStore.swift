import Foundation
import Combine

/// Everything the home screen lists: the routes that ship with the app, the
/// ones you imported yourself, and the ones you kept from the shared
/// library.
///
/// Bundled and saved routes are kept apart on disk so an app update can
/// never overwrite something you added.
@MainActor
final class RouteStore: ObservableObject {

    @Published private(set) var bundled: [Route] = []
    @Published private(set) var saved: [Route] = []
    @Published private(set) var islandFacts: [IslandFact] = []
    @Published private(set) var loadFailures: [String] = []

    var all: [Route] { bundled + saved }

    private let savedFileName = "saved-routes.json"

    init() {
        loadBundled()
        loadSaved()
    }

    // ── What ships with the app ───────────────────────────────────────

    private func loadBundled() {
        guard let manifest: RoutesManifest = decodeResource("routes-manifest") else {
            loadFailures.append("routes-manifest.json")
            return
        }

        var loaded: [Route] = []
        for file in manifest.files {
            let name = (file as NSString).deletingPathExtension
            if let route: Route = decodeResource(name) {
                loaded.append(route)
            } else {
                loadFailures.append(file)
            }
        }
        bundled = loaded

        if let facts: FactsFile = decodeResource("facts") {
            islandFacts = facts.facts
        }
    }

    /// Resources are copied into the bundle as a folder reference, so they
    /// keep their `data/` subdirectory. `Bundle.url(forResource:)` finds
    /// them either way, which keeps this working if that ever changes.
    private func decodeResource<T: Decodable>(_ name: String) -> T? {
        let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "data")
            ?? Bundle.main.url(forResource: name, withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            Log.warn("Could not decode \(name).json: \(error)")
            return nil
        }
    }

    // ── Your own routes ───────────────────────────────────────────────

    private var savedFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(savedFileName)
    }

    private func loadSaved() {
        guard let data = try? Data(contentsOf: savedFileURL) else { return }
        saved = (try? JSONDecoder().decode([Route].self, from: data)) ?? []
    }

    private func persistSaved() {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: savedFileURL, options: .atomic)
    }

    func add(_ route: Route) {
        // Saving a route you already have replaces it rather than making a
        // second copy — which is what you want when someone republishes a
        // shared route with better stories.
        if let index = saved.firstIndex(where: { $0.id == route.id }) {
            saved[index] = route
        } else {
            saved.append(route)
        }
        persistSaved()
    }

    func remove(id: String) {
        saved.removeAll { $0.id == id }
        persistSaved()
    }

    func contains(id: String) -> Bool {
        saved.contains { $0.id == id }
    }

    func route(id: String) -> Route? {
        all.first { $0.id == id }
    }

    /// Records the CloudKit record a saved route was published under, so
    /// the detail screen can offer to withdraw it later.
    func markPublished(id: String, recordName: String, authorName: String?) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].cloudRecordName = recordName
        saved[index].authorName = authorName
        persistSaved()
    }

    /// Renames a route you own. Bundled routes are not yours to rename —
    /// they are replaced wholesale by an app update, so a new name would
    /// vanish without warning.
    func rename(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].name = LocalizedText(both: trimmed)
        persistSaved()
    }

    /// Replaces a saved route wholesale — used after its stories have been
    /// rewritten on the device.
    func replace(_ route: Route) {
        guard let index = saved.firstIndex(where: { $0.id == route.id }) else { return }
        saved[index] = route
        persistSaved()
    }

    func markWithdrawn(id: String) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].cloudRecordName = nil
        persistSaved()
    }
}

// ── Grouping ──────────────────────────────────────────────────────────

/// Groups routes by country, then by region, and orders both by how close
/// they are to you.
///
/// Distance-first is the whole point of this screen: land at Olbia and the
/// Sardinian routes should be the first thing you see, without scrolling
/// past Friesland. With no location fix it falls back to alphabetical,
/// which is at least stable and predictable.
enum RouteGrouping {

    struct CountryGroup: Identifiable {
        var id: String { name }
        var name: String
        /// ISO code where we know it, so the header can carry a flag and
        /// the collapse state survives a language switch.
        var code: String?
        var regions: [RegionGroup]
        var distance: Double

        var routeCount: Int { regions.reduce(0) { $0 + $1.entries.count } }

        /// Stable across languages: the country name is translated, the
        /// code is not, and a remembered collapse should not reset because
        /// you switched to English.
        var collapseKey: String { code ?? name }

        /// Two regional indicator symbols. Falls back to a plain flag when
        /// the country is unknown, which is what custom routes get until
        /// they have been reverse-geocoded.
        var flag: String {
            guard let code, code.count == 2 else { return "🏳️" }
            var out = ""
            for scalar in code.uppercased().unicodeScalars {
                if let shifted = UnicodeScalar(127_397 + scalar.value) {
                    out.unicodeScalars.append(shifted)
                }
            }
            return out
        }
    }

    struct RegionGroup: Identifiable {
        var id: String { name }
        var name: String
        var entries: [Entry]
        var distance: Double
    }

    struct Entry: Identifiable {
        var id: String { route.id }
        var route: Route
        var distance: Double
        /// Position in the full list, so a route keeps the same colour on
        /// the overview map wherever it is grouped.
        var colorIndex: Int
    }

    static func group(_ routes: [Route], position: GeoPoint?, language: Language) -> [CountryGroup] {
        var countries: [String: [String: [Entry]]] = [:]
        var codes: [String: String] = [:]
        var order: [String] = []

        for (index, route) in routes.enumerated() {
            let labels = labelsFor(route, language)
            let countryKey = labels.country ?? (language == .nl ? "Overig" : "Elsewhere")
            let entry = Entry(
                route: route,
                distance: distanceTo(route, from: position),
                colorIndex: index
            )
            countries[countryKey, default: [:]][labels.region, default: []].append(entry)
            if let code = labels.code { codes[countryKey] = code }
            if !order.contains(countryKey) { order.append(countryKey) }
        }

        let groups = countries.map { countryName, regionMap -> CountryGroup in
            let regions = regionMap.map { regionName, entries -> RegionGroup in
                let sorted = entries.sorted { a, b in
                    if position != nil, a.distance != b.distance { return a.distance < b.distance }
                    return a.route.name[language].localizedCaseInsensitiveCompare(b.route.name[language]) == .orderedAscending
                }
                return RegionGroup(
                    name: regionName,
                    entries: sorted,
                    distance: sorted.map(\.distance).min() ?? .infinity
                )
            }
            .sorted(by: byDistanceThenName(position))

            return CountryGroup(
                name: countryName,
                code: codes[countryName],
                regions: regions,
                distance: regions.map(\.distance).min() ?? .infinity
            )
        }

        return groups.sorted { a, b in
            if position != nil, a.distance != b.distance { return a.distance < b.distance }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private static func byDistanceThenName(_ position: GeoPoint?) -> (RegionGroup, RegionGroup) -> Bool {
        { a, b in
            if position != nil, a.distance != b.distance { return a.distance < b.distance }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private static func labelsFor(_ route: Route, _ language: Language) -> (country: String?, code: String?, region: String) {
        // Bundled routes carry a hand-written region name and are all
        // Italian.
        let region = route.place?.region ?? route.region[language]
        let bundled = !(route.isCustom || route.isShared)
        let country = route.place?.country ?? (bundled ? "Italië" : nil)
        let code = route.place?.countryCode ?? (bundled ? "IT" : nil)
        return (country, code, region)
    }

    /// Shortest distance from a position to any part of a route.
    static func distanceTo(_ route: Route, from position: GeoPoint?) -> Double {
        guard let position, !route.waypoints.isEmpty else { return .infinity }
        return route.waypoints.map { Geo.distance(position, $0) }.min() ?? .infinity
    }
}
