import Foundation
import Combine
import MapKit

/// The numbered cycle-node network — fietsknooppunten in the Netherlands and
/// Belgium, Knotenpunkte across the German border, points-nœuds in Wallonia.
///
/// Worth having, because it is how people in those countries actually plan a
/// ride: nobody says "I'll cycle to Hilversum via the N417", they say "21,
/// 34, 56, 78". Being able to tap those numbers on the map is a far better
/// match for that than dropping anonymous pins.
///
/// Worth being honest about, too. This finds the *nodes*; it does not follow
/// the *signed network between* them. Apple routes from one node to the next
/// on its own judgement. With real cycling directions that is usually the
/// same cycle path the signs point down — the nodes sit on that network by
/// definition — but it is not a promise, and on a diversion it will differ.
///
/// The data is OpenStreetMap, read through Overpass. That is a free service
/// run by volunteers, so this only ever asks when you switch it on, only for
/// what is on screen, and remembers what it got.
@MainActor
final class CycleNodeService: ObservableObject {

    struct Node: Identifiable, Hashable {
        /// The OSM node id.
        var id: Int
        /// The number on the sign: "21", "34". Occasionally a letter.
        var ref: String
        var point: GeoPoint

        var coordinate: CLLocationCoordinate2D { point.coordinate }
    }

    enum State: Equatable {
        case idle
        case loading
        case ready(Int)
        case tooWide
        case none
        case failed(String)
    }

    @Published private(set) var nodes: [Node] = []
    @Published private(set) var state: State = .idle

    /// Above this the query would cover half a country and return thousands
    /// of pins you could not tell apart anyway. Zoom in instead.
    private let maxSpanDegrees = 0.55
    private var cache: [String: [Node]] = [:]

    // ── Fetching ──────────────────────────────────────────────────────

    func load(region: MKCoordinateRegion) async {
        guard region.span.latitudeDelta <= maxSpanDegrees,
              region.span.longitudeDelta <= maxSpanDegrees
        else {
            state = .tooWide
            return
        }

        let box = BoundingBox(region: region)
        if let cached = cache[box.key] {
            nodes = cached
            state = cached.isEmpty ? .none : .ready(cached.count)
            return
        }

        state = .loading
        do {
            let found = try await query(box)
            cache[box.key] = found
            nodes = found
            state = found.isEmpty ? .none : .ready(found.count)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func clear() {
        nodes = []
        state = .idle
    }

    private struct BoundingBox {
        var south: Double, west: Double, north: Double, east: Double

        init(region: MKCoordinateRegion) {
            south = region.center.latitude - region.span.latitudeDelta / 2
            north = region.center.latitude + region.span.latitudeDelta / 2
            west = region.center.longitude - region.span.longitudeDelta / 2
            east = region.center.longitude + region.span.longitudeDelta / 2
        }

        /// Rounded, so panning a few metres reuses the previous answer
        /// instead of asking a volunteer-run server the same question again.
        var key: String {
            String(format: "%.2f,%.2f,%.2f,%.2f", south, west, north, east)
        }

        var overpass: String {
            String(format: "%.5f,%.5f,%.5f,%.5f", south, west, north, east)
        }
    }

    private struct OverpassResponse: Decodable {
        struct Element: Decodable {
            var id: Int
            var lat: Double?
            var lon: Double?
            var tags: [String: String]?
        }
        var elements: [Element]
    }

    private func query(_ box: BoundingBox) async throws -> [Node] {
        // `rcn_ref` is the number on the sign for a recreational cycle
        // network; `rwn_ref` is its walking equivalent, left out here
        // because this is offered on the bike setting only.
        let overpassQL = """
            [out:json][timeout:25];
            node["rcn_ref"](\(box.overpass));
            out body;
            """

        var request = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        request.httpMethod = "POST"
        request.httpBody = "data=\(overpassQL.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
            .data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // Overpass asks that clients identify themselves so it can tell a
        // person's app from a scraper.
        request.setValue("Sardegna/1.0 (spoken road guide; personal use)",
                         forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            // 429 and 504 are Overpass saying it is busy, which it often is.
            throw ServiceError.busy(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(OverpassResponse.self, from: data)
        return decoded.elements.compactMap { element in
            guard let lat = element.lat, let lon = element.lon,
                  let ref = element.tags?["rcn_ref"], !ref.isEmpty
            else { return nil }
            return Node(id: element.id, ref: ref, point: GeoPoint(lat: lat, lon: lon))
        }
    }

    enum ServiceError: LocalizedError {
        case busy(Int)

        var errorDescription: String? {
            switch self {
            case .busy(let code):
                return "OpenStreetMap is druk (\(code)). Probeer het zo nog eens."
            }
        }
    }

    func message(_ language: Language) -> String? {
        switch state {
        case .idle, .loading:
            return nil
        case .ready:
            return nil
        case .tooWide:
            return Strings.text(.nodesZoomIn, language)
        case .none:
            return Strings.text(.nodesNone, language)
        case .failed(let reason):
            return reason
        }
    }
}
