//
//  CorridorDiscovery.swift
//  Sardegna
//
//  Zoekt punten langs een bestaande lijn in plaats van een lijn langs punten.
//  Overpass krijgt de vereenvoudigde polyline mee, Wikipedia wordt om de
//  paar kilometer bemonsterd.
//

import Foundation
import CoreLocation

public struct CorridorDiscovery: Sendable {

    public var corridor: CLLocationDistance
    public var overpassEndpoint: URL
    public var maximumResults: Int
    public var session: URLSession

    public init(corridor: CLLocationDistance = HighlightTuning.discoveryCorridor,
                overpassEndpoint: URL = URL(string: "https://overpass-api.de/api/interpreter")!,
                maximumResults: Int = 120,
                session: URLSession = .shared) {
        self.corridor = corridor
        self.overpassEndpoint = overpassEndpoint
        self.maximumResults = maximumResults
        self.session = session
    }

    // MARK: - Langs een lijn

    public func discover(along polyline: [CLLocationCoordinate2D],
                         taal: String) async -> [HighlightCandidate] {
        async let osm = overpass(along: polyline)
        async let wiki = wikipedia(along: polyline, taal: taal)
        let combined = await osm + (await wiki)
        return HighlightClassifier.deduplicate(combined)
    }

    /// Ruimere zoektocht rond één plek, voor het vervangscherm.
    public func discover(around center: CLLocationCoordinate2D,
                         radius: CLLocationDistance,
                         taal: String) async -> [HighlightCandidate] {
        async let osm = overpass(around: [center], radius: radius)
        async let wiki = wikipedia(points: [center], radius: radius, taal: taal)
        let combined = await osm + (await wiki)
        return HighlightClassifier.deduplicate(combined)
    }

    // MARK: - Overpass

    private func overpass(along polyline: [CLLocationCoordinate2D]) async -> [HighlightCandidate] {
        // Vereenvoudigen tot ongeveer 200 m, anders wordt de query enorm.
        let simplified = PolylineTools.simplify(polyline, tolerance: 200)
        // Overpass kan een lange coördinatenlijst aan, maar niet eindeloos.
        let chunks = stride(from: 0, to: simplified.count, by: 120).map {
            Array(simplified[$0..<min($0 + 120, simplified.count)])
        }
        var out: [HighlightCandidate] = []
        for chunk in chunks {
            out += await overpass(around: chunk, radius: corridor)
        }
        return out
    }

    private func overpass(around points: [CLLocationCoordinate2D],
                          radius: CLLocationDistance) async -> [HighlightCandidate] {
        guard !points.isEmpty else { return [] }
        let coords = points
            .map { String(format: "%.5f,%.5f", $0.latitude, $0.longitude) }
            .joined(separator: ",")
        let around = "around:\(Int(radius)),\(coords)"

        let query = """
        [out:json][timeout:40];
        (
          node(\(around))["historic"];
          way(\(around))["historic"];
          node(\(around))["tourism"~"^(viewpoint|attraction|museum|artwork|picnic_site)$"];
          way(\(around))["tourism"~"^(viewpoint|attraction|museum|artwork)$"];
          node(\(around))["natural"~"^(peak|cave_entrance|spring|beach|arch)$"];
          way(\(around))["natural"~"^(beach|water)$"]["name"];
          node(\(around))["man_made"~"^(lighthouse|tower|watermill|windmill)$"];
          node(\(around))["place"~"^(village|town|hamlet)$"];
          way(\(around))["waterway"="waterfall"];
          node(\(around))["waterway"="waterfall"];
        );
        out center \(maximumResults);
        """

        var request = URLRequest(url: overpassEndpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "data=\(query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
            .data(using: .utf8)

        do {
            let (data, _) = try await session.data(for: request)
            return Self.parseOverpass(data)
        } catch {
            return []
        }
    }

    private static func parseOverpass(_ data: Data) -> [HighlightCandidate] {
        struct Response: Decodable {
            struct Element: Decodable {
                struct Center: Decodable { let lat: Double; let lon: Double }
                let type: String
                let id: Int64
                let lat: Double?
                let lon: Double?
                let center: Center?
                let tags: [String: String]?
            }
            let elements: [Element]
        }

        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return [] }

        return decoded.elements.compactMap { element in
            let lat = element.lat ?? element.center?.lat
            let lon = element.lon ?? element.center?.lon
            guard let lat, let lon else { return nil }
            guard let tags = element.tags,
                  let name = tags["name"] ?? tags["name:nl"] ?? tags["name:en"],
                  !name.isEmpty else { return nil }

            let category = tags["historic"] ?? tags["tourism"] ?? tags["natural"]
                ?? tags["man_made"] ?? tags["place"] ?? tags["waterway"]

            return HighlightCandidate(
                id: "osm:\(element.type)/\(element.id)",
                name: name,
                subtitle: Self.readableCategory(category),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                category: category,
                wikipediaTitle: tags["wikipedia"].map { value in
                    value.contains(":") ? String(value.split(separator: ":", maxSplits: 1)[1]) : value
                },
                origin: .discovered)
        }
    }

    private static func readableCategory(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let map: [String: String] = [
            "viewpoint": "uitzichtpunt", "castle": "kasteel", "ruins": "ruïne",
            "archaeological_site": "opgraving", "church": "kerk", "monastery": "klooster",
            "tower": "toren", "lighthouse": "vuurtoren", "museum": "museum",
            "peak": "bergtop", "beach": "strand", "cave_entrance": "grot",
            "waterfall": "waterval", "village": "dorp", "town": "stadje",
            "hamlet": "gehucht", "spring": "bron", "monument": "monument",
            "memorial": "gedenkteken", "artwork": "kunstwerk", "windmill": "molen"
        ]
        return map[raw] ?? raw.replacingOccurrences(of: "_", with: " ")
    }

    // MARK: - Wikipedia

    private func wikipedia(along polyline: [CLLocationCoordinate2D],
                           taal: String) async -> [HighlightCandidate] {
        // Geosearch kan alleen punt plus straal, dus de route bemonsteren.
        let points = PolylineTools.sample(polyline, every: 5_000)
        return await wikipedia(points: points, radius: 2_500, taal: taal)
    }

    private func wikipedia(points: [CLLocationCoordinate2D],
                           radius: CLLocationDistance,
                           taal: String) async -> [HighlightCandidate] {
        let host = taal == "nl" ? "nl.wikipedia.org" : "en.wikipedia.org"
        var out: [HighlightCandidate] = []

        await withTaskGroup(of: [HighlightCandidate].self) { group in
            for point in points {
                group.addTask {
                    await geosearch(host: host,
                                    point: point,
                                    radius: min(radius, 10_000),
                                    session: session)
                }
            }
            for await batch in group { out += batch }
        }
        return out
    }

    private func geosearch(host: String,
                           point: CLLocationCoordinate2D,
                           radius: CLLocationDistance,
                           session: URLSession) async -> [HighlightCandidate] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/w/api.php"
        components.queryItems = [
            .init(name: "action", value: "query"),
            .init(name: "list", value: "geosearch"),
            .init(name: "gscoord", value: String(format: "%.5f|%.5f", point.latitude, point.longitude)),
            .init(name: "gsradius", value: String(Int(radius))),
            .init(name: "gslimit", value: "20"),
            .init(name: "format", value: "json"),
            .init(name: "origin", value: "*")
        ]
        guard let url = components.url else { return [] }

        struct Response: Decodable {
            struct Query: Decodable {
                struct Page: Decodable {
                    let pageid: Int
                    let title: String
                    let lat: Double
                    let lon: Double
                }
                let geosearch: [Page]
            }
            let query: Query?
        }

        do {
            let (data, _) = try await session.data(from: url)
            guard let decoded = try? JSONDecoder().decode(Response.self, from: data),
                  let pages = decoded.query?.geosearch else { return [] }
            return pages.map {
                HighlightCandidate(id: "wiki:\(host):\($0.pageid)",
                                   name: $0.title,
                                   subtitle: "Wikipedia",
                                   coordinate: .init(latitude: $0.lat, longitude: $0.lon),
                                   category: "wikipedia",
                                   wikipediaTitle: $0.title,
                                   origin: .discovered)
            }
        } catch {
            return []
        }
    }
}
