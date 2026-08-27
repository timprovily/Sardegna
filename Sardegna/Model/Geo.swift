import Foundation
import CoreLocation

/// The small pile of geometry every other module leans on. Straight ports
/// of the web app's versions, so the guide fires in the same places.
enum Geo {

    /// Haversine distance in metres.
    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let lat1 = a.lat * .pi / 180
        let lat2 = b.lat * .pi / 180
        let h = pow(sin(dLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(dLon / 2), 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        distance(GeoPoint(a), GeoPoint(b))
    }

    /// Shortest distance in metres from a point to a polyline.
    static func distanceToPolyline(_ point: GeoPoint, _ line: [GeoPoint]) -> Double {
        guard !line.isEmpty else { return .infinity }
        guard line.count > 1 else { return distance(point, line[0]) }

        var best = Double.infinity
        for i in 0..<(line.count - 1) {
            let d = distanceToSegment(point, line[i], line[i + 1])
            if d < best { best = d }
        }
        return best
    }

    private static func distanceToSegment(_ p: GeoPoint, _ a: GeoPoint, _ b: GeoPoint) -> Double {
        // A local flat approximation, which is entirely fine at the scale
        // of one road segment.
        let metresPerDegreeLon = 111_320 * cos(a.lat * .pi / 180)
        let metresPerDegreeLat = 110_540.0

        let bx = (b.lon - a.lon) * metresPerDegreeLon
        let by = (b.lat - a.lat) * metresPerDegreeLat
        let px = (p.lon - a.lon) * metresPerDegreeLon
        let py = (p.lat - a.lat) * metresPerDegreeLat

        let lengthSquared = bx * bx + by * by
        var t = lengthSquared > 0 ? (px * bx + py * by) / lengthSquared : 0
        t = max(0, min(1, t))

        let dx = px - t * bx
        let dy = py - t * by
        return sqrt(dx * dx + dy * dy)
    }

    /// Index of the polyline vertex closest to a point, with its distance.
    /// This is how the app knows *where along* a route you are, as opposed
    /// to merely how far you are from it.
    static func nearestIndex(_ point: GeoPoint, _ line: [GeoPoint]) -> (index: Int, distance: Double) {
        var bestIndex = 0
        var bestDistance = Double.infinity
        for (i, vertex) in line.enumerated() {
            let d = distance(point, vertex)
            if d < bestDistance {
                bestDistance = d
                bestIndex = i
            }
        }
        return (bestIndex, bestDistance)
    }

    /// Total length of a polyline in metres.
    static func length(of line: [GeoPoint]) -> Double {
        guard line.count > 1 else { return 0 }
        var total = 0.0
        for i in 1..<line.count {
            total += distance(line[i - 1], line[i])
        }
        return total
    }

    /// Compass bearing in degrees from one point to another.
    static func bearing(from a: GeoPoint, to b: GeoPoint) -> Double {
        let lat1 = a.lat * .pi / 180
        let lat2 = b.lat * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi
        return degrees.truncatingRemainder(dividingBy: 360)
    }

    /// Signed difference between two bearings, in the range -180…180.
    /// Negative is a turn to the left, positive to the right.
    static func bearingDelta(from: Double, to: Double) -> Double {
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    /// The point you reach by setting off from `origin` on a bearing and
    /// travelling `metres`. Used by the drive camera to look up the road
    /// rather than straight down at the bonnet.
    static func destination(from origin: GeoPoint, bearingDegrees: Double, metres: Double) -> GeoPoint {
        let earthRadius = 6_371_000.0
        let angular = metres / earthRadius
        let bearing = bearingDegrees * .pi / 180
        let lat1 = origin.lat * .pi / 180
        let lon1 = origin.lon * .pi / 180

        let lat2 = asin(sin(lat1) * cos(angular) + cos(lat1) * sin(angular) * cos(bearing))
        let lon2 = lon1 + atan2(
            sin(bearing) * sin(angular) * cos(lat1),
            cos(angular) - sin(lat1) * sin(lat2)
        )
        return GeoPoint(lat: lat2 * 180 / .pi, lon: lon2 * 180 / .pi)
    }

    /// Keeps `count` points spread evenly across a list.
    static func thinEvenly(_ points: [GeoPoint], to count: Int) -> [GeoPoint] {
        guard points.count > count, count > 0 else { return points }
        let step = Double(points.count) / Double(count)
        var out: [GeoPoint] = []
        for i in 0..<count {
            out.append(points[Int(Double(i) * step)])
        }
        if let last = points.last, out.last != last { out.append(last) }
        return out
    }

    /// Picks points spaced roughly `spacing` metres apart along a track.
    static func sample(_ points: [GeoPoint], spacingMetres spacing: Double) -> [GeoPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        var samples = [first]
        var accumulated = 0.0
        for i in 1..<points.count {
            accumulated += distance(points[i - 1], points[i])
            if accumulated >= spacing {
                samples.append(points[i])
                accumulated = 0
            }
        }
        if let tail = samples.last, distance(tail, last) > spacing / 2 {
            samples.append(last)
        }
        return samples
    }

    /// "340 m", "12,4 km" — in the app's language, not the phone's.
    static func formatDistance(_ metres: Double?, _ language: Language) -> String {
        guard let metres, metres.isFinite else { return "—" }
        if metres < 1000 {
            return "\(Int((metres / 10).rounded()) * 10) m"
        }
        let km = metres / 1000
        let formatter = NumberFormatter()
        formatter.locale = language.locale
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        let text = formatter.string(from: NSNumber(value: km)) ?? String(format: "%.1f", km)
        return "\(text) km"
    }

    /// "hier", "12 km", "340 km" — or nothing at all when we do not know
    /// where you are.
    static func proximityLabel(_ metres: Double, _ language: Language) -> String {
        guard metres.isFinite else { return "" }
        if metres < 1000 { return language == .nl ? "hier" : "here" }
        if metres < 100_000 { return "\(Int((metres / 1000).rounded())) km" }
        return "\(Int((metres / 10_000).rounded()) * 10) km"
    }
}
