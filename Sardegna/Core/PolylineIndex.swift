//
//  PolylineIndex.swift
//  Sardegna
//
//  De meetlaag waar alles aan hangt: waar ligt een punt ten opzichte van de
//  lijn, hoe ver ben je onderweg, en aan welke kant rijdt het voorbij.
//

import Foundation
import CoreLocation

public enum Side: String, Codable, Sendable {
    case left, right, ahead

    /// Voor uitspraak. `taal` is "nl" of "en".
    public func spoken(_ taal: String) -> String {
        switch (self, taal) {
        case (.left, "nl"):  return "links"
        case (.right, "nl"): return "rechts"
        case (.ahead, "nl"): return "recht vooruit"
        case (.left, _):     return "on your left"
        case (.right, _):    return "on your right"
        case (.ahead, _):    return "straight ahead"
        }
    }
}

public struct PolylineIndex: Sendable {

    public let coordinates: [CLLocationCoordinate2D]
    /// Afstand vanaf het begin tot en met elk hoekpunt.
    public let cumulative: [CLLocationDistance]
    public var length: CLLocationDistance { cumulative.last ?? 0 }
    private let projection: PlanarProjection
    private let points: [PlanarProjection.Point]

    public init(_ coordinates: [CLLocationCoordinate2D]) {
        let clean = coordinates.filter { $0.isUsable }
        self.coordinates = clean
        var running: [CLLocationDistance] = []
        running.reserveCapacity(clean.count)
        var total: CLLocationDistance = 0
        for (i, c) in clean.enumerated() {
            if i > 0 { total += clean[i - 1].distance(to: c) }
            running.append(total)
        }
        self.cumulative = running
        let origin = clean.first ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
        self.projection = PlanarProjection(origin: origin)
        self.points = clean.map { projection.project($0) }
    }

    // MARK: - Snappen

    public struct Snap: Sendable {
        /// Afstand langs de route tot het geprojecteerde punt.
        public var alongRoute: CLLocationDistance
        /// Loodrechte afstand tot de lijn.
        public var offset: CLLocationDistance
        public var side: Side
        public var segmentIndex: Int
        public var snapped: CLLocationCoordinate2D
        /// Rijrichting van de route ter plaatse.
        public var heading: Double
    }

    /// Dichtstbijzijnde punt op de lijn. Nil bij een lege of te korte lijn.
    public func snap(_ c: CLLocationCoordinate2D) -> Snap? {
        guard points.count >= 2 else { return nil }
        let p = projection.project(c)

        var bestDistance = Double.greatestFiniteMagnitude
        var bestIndex = 0
        var bestT = 0.0

        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            let ab = b - a
            let len2 = ab.dot(ab)
            let t: Double = len2 <= 0 ? 0 : max(0, min(1, (p - a).dot(ab) / len2))
            let proj = a + ab * t
            let d = (p - proj).length
            if d < bestDistance {
                bestDistance = d
                bestIndex = i
                bestT = t
            }
        }

        let a = points[bestIndex], b = points[bestIndex + 1]
        let ab = b - a
        let projected = a + ab * bestT
        let snappedCoord = projection.unproject(projected)
        let segmentLength = coordinates[bestIndex].distance(to: coordinates[bestIndex + 1])
        let along = cumulative[bestIndex] + segmentLength * bestT

        // Zijde uit het kruisproduct van rijrichting en vector naar het punt.
        let toPoint = p - projected
        let side: Side
        if bestDistance < 8 {
            side = .ahead
        } else {
            side = ab.cross(toPoint) < 0 ? .right : .left
        }

        return Snap(alongRoute: along,
                    offset: bestDistance,
                    side: side,
                    segmentIndex: bestIndex,
                    snapped: snappedCoord,
                    heading: heading(at: along))
    }

    // MARK: - Bevragen

    public func coordinate(at along: CLLocationDistance) -> CLLocationCoordinate2D? {
        guard !coordinates.isEmpty else { return nil }
        if along <= 0 { return coordinates.first }
        if along >= length { return coordinates.last }
        guard let i = segmentIndex(containing: along) else { return coordinates.last }
        let segmentStart = cumulative[i]
        let segmentLength = coordinates[i].distance(to: coordinates[i + 1])
        guard segmentLength > 0 else { return coordinates[i] }
        let t = (along - segmentStart) / segmentLength
        let bearing = coordinates[i].bearing(to: coordinates[i + 1])
        return coordinates[i].offset(meters: segmentLength * t, bearing: bearing)
    }

    /// Koers ter plaatse, gemeten over een venster ervoor en erna. Dit is
    /// dezelfde 80-meter-methode als de afslagrichting in de navigatie.
    public func heading(at along: CLLocationDistance, window: CLLocationDistance = 80) -> Double {
        guard coordinates.count >= 2 else { return 0 }
        let before = coordinate(at: max(0, along - window)) ?? coordinates.first!
        let after = coordinate(at: min(length, along + window)) ?? coordinates.last!
        if before.distance(to: after) < 1 {
            return coordinates.first!.bearing(to: coordinates.last!)
        }
        return before.bearing(to: after)
    }

    /// Deel van de lijn tussen twee afstanden, inclusief exacte eindpunten.
    public func slice(from: CLLocationDistance, to: CLLocationDistance) -> [CLLocationCoordinate2D] {
        let lo = max(0, min(from, to))
        let hi = min(length, max(from, to))
        guard hi > lo, let start = coordinate(at: lo), let end = coordinate(at: hi) else { return [] }
        var out: [CLLocationCoordinate2D] = [start]
        for (i, c) in coordinates.enumerated() where cumulative[i] > lo && cumulative[i] < hi {
            out.append(c)
        }
        out.append(end)
        return out
    }

    private func segmentIndex(containing along: CLLocationDistance) -> Int? {
        guard coordinates.count >= 2 else { return nil }
        var lo = 0, hi = cumulative.count - 1
        while lo < hi - 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= along { lo = mid } else { hi = mid }
        }
        return min(lo, coordinates.count - 2)
    }
}

// MARK: - Verdichten en vereenvoudigen

public enum PolylineTools {

    /// Extra punten invoegen zodat de afstand tussen opeenvolgende punten
    /// hoogstens `every` meter is. Nodig voor betrouwbare overlapmeting.
    public static func densify(_ coords: [CLLocationCoordinate2D],
                               every: CLLocationDistance = 10) -> [CLLocationCoordinate2D] {
        guard coords.count >= 2, every > 0 else { return coords }
        var out: [CLLocationCoordinate2D] = [coords[0]]
        for i in 0..<(coords.count - 1) {
            let a = coords[i], b = coords[i + 1]
            let d = a.distance(to: b)
            if d > every {
                let steps = Int(d / every)
                let bearing = a.bearing(to: b)
                for s in 1...steps {
                    out.append(a.offset(meters: Double(s) * every, bearing: bearing))
                }
            }
            out.append(b)
        }
        return out
    }

    /// Douglas-Peucker met tolerantie in meters.
    public static func simplify(_ coords: [CLLocationCoordinate2D],
                                tolerance: CLLocationDistance = 200) -> [CLLocationCoordinate2D] {
        guard coords.count > 2 else { return coords }
        let projection = PlanarProjection(origin: coords[0])
        let points = coords.map { projection.project($0) }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        reduce(points, 0, points.count - 1, tolerance, &keep)
        return zip(coords, keep).compactMap { $1 ? $0 : nil }
    }

    private static func reduce(_ p: [PlanarProjection.Point],
                               _ first: Int, _ last: Int,
                               _ tolerance: Double,
                               _ keep: inout [Bool]) {
        guard last > first + 1 else { return }
        let a = p[first], b = p[last]
        let ab = b - a
        let len2 = ab.dot(ab)
        var maxDistance = 0.0
        var maxIndex = first

        for i in (first + 1)..<last {
            let t: Double = len2 <= 0 ? 0 : max(0, min(1, (p[i] - a).dot(ab) / len2))
            let d = (p[i] - (a + ab * t)).length
            if d > maxDistance { maxDistance = d; maxIndex = i }
        }

        if maxDistance > tolerance {
            keep[maxIndex] = true
            reduce(p, first, maxIndex, tolerance, &keep)
            reduce(p, maxIndex, last, tolerance, &keep)
        }
    }

    /// Punten om de zoveel meter, voor bemonstering (Wikipedia-geosearch).
    public static func sample(_ coords: [CLLocationCoordinate2D],
                              every: CLLocationDistance) -> [CLLocationCoordinate2D] {
        let index = PolylineIndex(coords)
        guard index.length > 0 else { return coords }
        var out: [CLLocationCoordinate2D] = []
        var d: CLLocationDistance = 0
        while d <= index.length {
            if let c = index.coordinate(at: d) { out.append(c) }
            d += every
        }
        if let last = coords.last { out.append(last) }
        return out
    }
}
