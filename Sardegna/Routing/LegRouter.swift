//
//  LegRouter.swift
//  Sardegna
//
//  Eén plek waar MKDirections wordt aangeroepen. MapKit knijpt af bij te veel
//  aanvragen kort na elkaar, dus alles loopt door één actor met een pauze en
//  een geheugencache.
//

import Foundation
import MapKit

public struct RouteLeg: @unchecked Sendable {
    // @unchecked omdat MKRoute.Step zelf niet Sendable is; we lezen hem alleen.
    public var polyline: [CLLocationCoordinate2D]
    public var distance: CLLocationDistance
    public var expectedTravelTime: TimeInterval
    /// Waar wordt met een rechte lijn overbrugd omdat MapKit niets vond.
    public var isBridged: Bool
    /// De onderliggende MKRoute, als je de stappen nog nodig hebt.
    public var steps: [MKRoute.Step]

    public init(polyline: [CLLocationCoordinate2D],
                distance: CLLocationDistance,
                expectedTravelTime: TimeInterval,
                isBridged: Bool = false,
                steps: [MKRoute.Step] = []) {
        self.polyline = polyline
        self.distance = distance
        self.expectedTravelTime = expectedTravelTime
        self.isBridged = isBridged
        self.steps = steps
    }

    public static func bridge(from a: CLLocationCoordinate2D,
                              to b: CLLocationCoordinate2D,
                              assumedSpeed: CLLocationSpeed = 16) -> RouteLeg {
        let d = a.distance(to: b)
        return RouteLeg(polyline: [a, b],
                        distance: d,
                        expectedTravelTime: d / max(assumedSpeed, 1),
                        isBridged: true)
    }
}

public actor LegRouter {

    public static let shared = LegRouter()

    private var cache: [String: RouteLeg] = [:]
    private var lastRequest: Date = .distantPast
    /// MapKit accepteert ongeveer vijftig aanvragen per minuut. Ruim eronder
    /// blijven scheelt mislukte trajecten.
    private let minimumInterval: TimeInterval = 0.35

    public init() {}

    // MARK: - Aanvragen

    /// Eén traject tussen twee punten. Gooit niet: bij falen komt er een
    /// overbrugd been terug, zodat de rest van de route intact blijft.
    public func leg(from origin: CLLocationCoordinate2D,
                    to destination: CLLocationCoordinate2D,
                    transport: MKDirectionsTransportType,
                    preferAlternates: Bool = false) async -> RouteLeg {

        let key = cacheKey(origin, destination, transport, preferAlternates)
        if let hit = cache[key] { return hit }

        await throttle()

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = transport
        request.requestsAlternateRoutes = preferAlternates

        do {
            let response = try await MKDirections(request: request).calculate()
            guard let best = response.routes.first else {
                return RouteLeg.bridge(from: origin, to: destination)
            }
            let leg = Self.makeLeg(best)
            cache[key] = leg
            return leg
        } catch {
            return RouteLeg.bridge(from: origin, to: destination)
        }
    }

    /// Alle varianten tussen twee punten, voor de lus-zoeker.
    public func alternates(from origin: CLLocationCoordinate2D,
                           to destination: CLLocationCoordinate2D,
                           transport: MKDirectionsTransportType) async -> [RouteLeg] {
        await throttle()
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = transport
        request.requestsAlternateRoutes = true
        do {
            let response = try await MKDirections(request: request).calculate()
            return response.routes.map(Self.makeLeg)
        } catch {
            return []
        }
    }

    /// Ketting van punten: MapKit routeert tussen twee punten, dus n punten
    /// worden n-1 gekoppelde aanvragen.
    public func chain(_ points: [CLLocationCoordinate2D],
                      transport: MKDirectionsTransportType) async -> [RouteLeg] {
        guard points.count >= 2 else { return [] }
        var legs: [RouteLeg] = []
        for i in 0..<(points.count - 1) {
            legs.append(await leg(from: points[i], to: points[i + 1], transport: transport))
        }
        return legs
    }

    public func clearCache() { cache.removeAll() }

    // MARK: - Intern

    private func throttle() async {
        let elapsed = Date().timeIntervalSince(lastRequest)
        if elapsed < minimumInterval {
            let wait = minimumInterval - elapsed
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        lastRequest = Date()
    }

    private func cacheKey(_ a: CLLocationCoordinate2D,
                          _ b: CLLocationCoordinate2D,
                          _ t: MKDirectionsTransportType,
                          _ alt: Bool) -> String {
        String(format: "%.5f,%.5f>%.5f,%.5f|%u|%@",
               a.latitude, a.longitude, b.latitude, b.longitude,
               t.rawValue, alt ? "a" : "s")
    }

    private nonisolated static func makeLeg(_ route: MKRoute) -> RouteLeg {
        RouteLeg(polyline: route.polyline.coordinates,
                 distance: route.distance,
                 expectedTravelTime: route.expectedTravelTime,
                 isBridged: false,
                 steps: route.steps)
    }
}

// MARK: - MKPolyline naar coördinaten

public extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var coords = [CLLocationCoordinate2D](repeating: .init(),
                                              count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}

public extension Array where Element == RouteLeg {
    var joinedPolyline: [CLLocationCoordinate2D] {
        var out: [CLLocationCoordinate2D] = []
        for leg in self {
            if let last = out.last, let first = leg.polyline.first,
               last.distance(to: first) < 1 {
                out.append(contentsOf: leg.polyline.dropFirst())
            } else {
                out.append(contentsOf: leg.polyline)
            }
        }
        return out
    }

    var totalDistance: CLLocationDistance { reduce(0) { $0 + $1.distance } }
    var totalTime: TimeInterval { reduce(0) { $0 + $1.expectedTravelTime } }
}
