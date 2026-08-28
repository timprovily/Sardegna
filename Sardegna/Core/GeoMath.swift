//
//  GeoMath.swift
//  Sardegna
//
//  Rekenwerk op coördinaten. Geen afhankelijkheden buiten CoreLocation,
//  zodat dit bestand los te testen is.
//

import Foundation
import CoreLocation

// MARK: - Hoeken

public extension Double {
    /// Naar het bereik 0..<360.
    var normalized360: Double {
        let v = truncatingRemainder(dividingBy: 360)
        return v < 0 ? v + 360 : v
    }

    /// Naar het bereik -180..<180. Positief = met de klok mee (rechts).
    var normalized180: Double {
        let v = normalized360
        return v > 180 ? v - 360 : v
    }

    var degreesToRadians: Double { self * .pi / 180 }
    var radiansToDegrees: Double { self * 180 / .pi }
}

// MARK: - Coördinaten

public extension CLLocationCoordinate2D {

    func distance(to other: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }

    /// Beginkoers in graden. 0 = noord, met de klok mee.
    func bearing(to other: CLLocationCoordinate2D) -> Double {
        let f1 = latitude.degreesToRadians
        let f2 = other.latitude.degreesToRadians
        let dl = (other.longitude - longitude).degreesToRadians
        let y = sin(dl) * cos(f2)
        let x = cos(f1) * sin(f2) - sin(f1) * cos(f2) * cos(dl)
        return atan2(y, x).radiansToDegrees.normalized360
    }

    /// Nieuw punt op `meters` afstand onder koers `bearing`.
    func offset(meters: CLLocationDistance, bearing: Double) -> CLLocationCoordinate2D {
        let radius = 6_371_000.0
        let d = meters / radius
        let t = bearing.degreesToRadians
        let f1 = latitude.degreesToRadians
        let l1 = longitude.degreesToRadians
        let f2 = asin(sin(f1) * cos(d) + cos(f1) * sin(d) * cos(t))
        let l2 = l1 + atan2(sin(t) * sin(d) * cos(f1), cos(d) - sin(f1) * sin(f2))
        return CLLocationCoordinate2D(latitude: f2.radiansToDegrees,
                                      longitude: l2.radiansToDegrees)
    }

    var isUsable: Bool {
        CLLocationCoordinate2DIsValid(self) && !(latitude == 0 && longitude == 0)
    }
}

// MARK: - Vlakke projectie

/// Equirectangulaire projectie rond een oorsprong. Over enkele tientallen
/// kilometers ruim nauwkeurig genoeg voor snappen en vereenvoudigen, en
/// veel goedkoper dan bolmeetkunde per punt.
public struct PlanarProjection {
    public let origin: CLLocationCoordinate2D
    private let metersPerDegreeLat = 111_132.0
    private let metersPerDegreeLon: Double

    public init(origin: CLLocationCoordinate2D) {
        self.origin = origin
        self.metersPerDegreeLon = 111_320.0 * cos(origin.latitude.degreesToRadians)
    }

    public struct Point {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    public func project(_ c: CLLocationCoordinate2D) -> Point {
        Point(x: (c.longitude - origin.longitude) * metersPerDegreeLon,
              y: (c.latitude - origin.latitude) * metersPerDegreeLat)
    }

    public func unproject(_ p: Point) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: origin.latitude + p.y / metersPerDegreeLat,
                               longitude: origin.longitude + p.x / metersPerDegreeLon)
    }
}

public extension PlanarProjection.Point {
    static func - (a: Self, b: Self) -> Self { .init(x: a.x - b.x, y: a.y - b.y) }
    static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y) }
    static func * (a: Self, s: Double) -> Self { .init(x: a.x * s, y: a.y * s) }
    var length: Double { (x * x + y * y).squareRoot() }
    func dot(_ o: Self) -> Double { x * o.x + y * o.y }
    func cross(_ o: Self) -> Double { x * o.y - y * o.x }
}
