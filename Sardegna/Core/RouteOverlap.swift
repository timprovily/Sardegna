//
//  RouteOverlap.swift
//  Sardegna
//
//  Detecteert of twee stukken route over dezelfde weg lopen. Wordt gebruikt
//  om "heen en weer naar een highlight" te herkennen, en is ook bruikbaar in
//  de bochtigheidsgenerator om terugkerende omwegen af te keuren.
//

import Foundation
import CoreLocation

public enum RouteOverlap {

    /// Rastercel van ongeveer `size` meter. Grof genoeg om een weg met twee
    /// rijrichtingen als dezelfde weg te zien, fijn genoeg om parallelwegen
    /// te scheiden.
    public static func gridKeys(_ coords: [CLLocationCoordinate2D],
                                size: CLLocationDistance = 25) -> Set<Int64> {
        guard let first = coords.first else { return [] }
        let projection = PlanarProjection(origin: first)
        var keys = Set<Int64>()
        for c in coords {
            let p = projection.project(c)
            let gx = Int64((p.x / size).rounded(.down))
            let gy = Int64((p.y / size).rounded(.down))
            keys.insert(gx &* 1_000_003 &+ gy)
        }
        return keys
    }

    /// Aandeel van het kortste been dat over hetzelfde wegdek loopt: 0 = geheel
    /// verschillend, 1 = exact dezelfde weg terug.
    ///
    /// Beide benen worden eerst verdicht, anders missen lange rechte stukken
    /// hun tussenliggende cellen en lijkt de overlap kunstmatig laag.
    public static func fraction(_ a: [CLLocationCoordinate2D],
                                _ b: [CLLocationCoordinate2D],
                                cellSize: CLLocationDistance = 25) -> Double {
        guard a.count >= 2, b.count >= 2, let origin = a.first else { return 0 }
        let projection = PlanarProjection(origin: origin)

        func keys(_ coords: [CLLocationCoordinate2D]) -> Set<Int64> {
            var out = Set<Int64>()
            for c in PolylineTools.densify(coords, every: cellSize / 2) {
                let p = projection.project(c)
                let gx = Int64((p.x / cellSize).rounded(.down))
                let gy = Int64((p.y / cellSize).rounded(.down))
                out.insert(gx &* 1_000_003 &+ gy)
            }
            return out
        }

        let ka = keys(a), kb = keys(b)
        guard !ka.isEmpty, !kb.isEmpty else { return 0 }
        let shared = ka.intersection(kb).count
        return Double(shared) / Double(min(ka.count, kb.count))
    }

    /// Zelfoverlap: loopt een enkele lijn over zichzelf heen? Handig om een
    /// hele route te beoordelen nadat er waypoints zijn toegevoegd.
    public static func selfOverlapFraction(_ coords: [CLLocationCoordinate2D],
                                           cellSize: CLLocationDistance = 25) -> Double {
        guard coords.count >= 4, let origin = coords.first else { return 0 }
        let projection = PlanarProjection(origin: origin)
        var seen: [Int64: Int] = [:]
        var total = 0
        var repeats = 0
        for c in PolylineTools.densify(coords, every: cellSize / 2) {
            let p = projection.project(c)
            let gx = Int64((p.x / cellSize).rounded(.down))
            let gy = Int64((p.y / cellSize).rounded(.down))
            let key = gx &* 1_000_003 &+ gy
            total += 1
            let count = (seen[key] ?? 0) + 1
            seen[key] = count
            if count > 1 { repeats += 1 }
        }
        return total > 0 ? Double(repeats) / Double(total) : 0
    }

    /// Beschrijft een doodlopende aftakking: erheen en over dezelfde weg terug.
    public struct Spur: Codable, Hashable, Sendable {
        /// Enkele reis in meters.
        public var oneWayDistance: CLLocationDistance
        /// Extra reistijd ten opzichte van doorrijden.
        public var extraTime: TimeInterval
        public var overlap: Double

        public init(oneWayDistance: CLLocationDistance, extraTime: TimeInterval, overlap: Double) {
            self.oneWayDistance = oneWayDistance
            self.extraTime = extraTime
            self.overlap = overlap
        }

        public func label(_ taal: String) -> String {
            let km = String(format: "%.1f", oneWayDistance / 1000)
            return taal == "nl" ? "heen en terug, 2 × \(km) km"
                                : "there and back, 2 × \(km) km"
        }
    }
}
