import Foundation
import CoreLocation
import MapKit

/// Measures places against a line, and decides what the line should do
/// about the ones that are not on it.
///
/// Everything here works on `GeoPoint` and leans on `Geo`, so it sits
/// alongside `RoutePlanner` rather than duplicating it.
enum RouteShaper {

    // ── Measuring ─────────────────────────────────────────────────────

    /// Distance travelled along the line to reach each vertex.
    static func cumulative(_ line: [GeoPoint]) -> [Double] {
        var running: [Double] = []
        running.reserveCapacity(line.count)
        var total = 0.0
        for (index, point) in line.enumerated() {
            if index > 0 { total += Geo.distance(line[index - 1], point) }
            running.append(total)
        }
        return running
    }

    /// The direction of travel at a vertex, measured over eighty metres
    /// either side — the same window the manoeuvre code uses, so a place
    /// and a turn agree about which way the car is pointing.
    static func heading(at index: Int, in line: [GeoPoint], window: Double = 80) -> Double {
        guard line.count > 1 else { return 0 }
        let before = walk(from: index, in: line, metres: window, forward: false)
        let after = walk(from: index, in: line, metres: window, forward: true)
        guard before != after else {
            return Geo.bearing(from: line[max(0, index - 1)], to: line[min(line.count - 1, index + 1)])
        }
        return Geo.bearing(from: line[before], to: line[after])
    }

    private static func walk(from index: Int, in line: [GeoPoint], metres: Double, forward: Bool) -> Int {
        var covered = 0.0
        var cursor = index
        while covered < metres {
            let next = forward ? cursor + 1 : cursor - 1
            guard next >= 0, next < line.count else { break }
            covered += Geo.distance(line[cursor], line[next])
            cursor = next
        }
        return cursor
    }

    /// Which side of the car a place passes on.
    ///
    /// Positive bearing delta means the place lies clockwise of the
    /// direction of travel, which is the right-hand side. Anything almost
    /// on the line is called straight ahead rather than guessed at.
    static func side(of place: GeoPoint,
                     at index: Int,
                     in line: [GeoPoint],
                     offRoute: Double) -> RoadSide {
        guard offRoute >= Tuning.roadside / 4, line.count > 1 else { return .ahead }
        let travel = heading(at: index, in: line)
        let toPlace = Geo.bearing(from: line[index], to: place)
        let delta = Geo.bearingDelta(from: travel, to: toPlace)
        return delta >= 0 ? .right : .left
    }

    /// Measures every highlight against a line. Roles come out as a first
    /// guess: anything inside the corridor is `driveBy`, anything outside
    /// is flagged for the detour check.
    static func measure(_ highlights: [Highlight],
                        along line: [GeoPoint],
                        overrides: [String: HighlightRole] = [:]) -> [String: Placement] {
        guard line.count > 1 else { return [:] }
        let distances = cumulative(line)
        var out: [String: Placement] = [:]

        for highlight in highlights {
            let (index, _) = Geo.nearestIndex(highlight.point, line)
            let offRoute = Geo.distanceToPolyline(highlight.point, line)
            let placement = Placement(
                role: overrides[highlight.id]
                    ?? (offRoute <= Tuning.visible ? .driveBy : .detour),
                alongMetres: distances[min(index, distances.count - 1)],
                offRouteMetres: offRoute,
                side: side(of: highlight.point, at: index, in: line, offRoute: offRoute),
                detourSeconds: nil,
                spur: nil,
                note: nil
            )
            out[highlight.id] = placement
        }
        return out
    }

    // ── Overlap ───────────────────────────────────────────────────────

    /// How much of the shorter of two legs runs over the same tarmac as
    /// the other, from 0 to 1.
    ///
    /// Both legs are thickened to a point every twelve metres first,
    /// otherwise a long straight contributes two cells and the overlap
    /// comes out artificially low. Twenty-five metre cells are coarse
    /// enough to call the two directions of one road the same road, and
    /// fine enough to keep a parallel road separate.
    static func overlap(_ a: [GeoPoint], _ b: [GeoPoint], cellMetres: Double = 25) -> Double {
        guard a.count > 1, b.count > 1, let origin = a.first else { return 0 }
        let latScale = 110_540.0
        let lonScale = 111_320 * cos(origin.lat * .pi / 180)

        func cells(_ line: [GeoPoint]) -> Set<Int64> {
            var out = Set<Int64>()
            for point in densify(line, every: cellMetres / 2) {
                let x = Int64((((point.lon - origin.lon) * lonScale) / cellMetres).rounded(.down))
                let y = Int64((((point.lat - origin.lat) * latScale) / cellMetres).rounded(.down))
                out.insert(x &* 1_000_003 &+ y)
            }
            return out
        }

        let ca = cells(a), cb = cells(b)
        guard !ca.isEmpty, !cb.isEmpty else { return 0 }
        return Double(ca.intersection(cb).count) / Double(min(ca.count, cb.count))
    }

    /// Extra points so no gap is longer than `every` metres.
    static func densify(_ line: [GeoPoint], every: Double) -> [GeoPoint] {
        guard line.count > 1, every > 0 else { return line }
        var out: [GeoPoint] = [line[0]]
        for index in 0..<(line.count - 1) {
            let from = line[index], to = line[index + 1]
            let span = Geo.distance(from, to)
            if span > every {
                let bearing = Geo.bearing(from: from, to: to)
                for step in 1..<Int(span / every) {
                    out.append(Geo.destination(from: from,
                                               bearingDegrees: bearing,
                                               metres: Double(step) * every))
                }
            }
            out.append(to)
        }
        return out
    }

    /// Does a whole line double back over itself? A sanity check after
    /// several detours have been slotted in.
    static func selfOverlap(_ line: [GeoPoint], cellMetres: Double = 25) -> Double {
        guard line.count > 3, let origin = line.first else { return 0 }
        let latScale = 110_540.0
        let lonScale = 111_320 * cos(origin.lat * .pi / 180)
        var seen = Set<Int64>()
        var total = 0, repeats = 0
        for point in densify(line, every: cellMetres / 2) {
            let x = Int64((((point.lon - origin.lon) * lonScale) / cellMetres).rounded(.down))
            let y = Int64((((point.lat - origin.lat) * latScale) / cellMetres).rounded(.down))
            let key = x &* 1_000_003 &+ y
            total += 1
            if !seen.insert(key).inserted { repeats += 1 }
        }
        return total > 0 ? Double(repeats) / Double(total) : 0
    }

    // ── Deciding ──────────────────────────────────────────────────────

    enum Decision {
        /// Leave the line alone; speak in passing.
        case driveBy
        /// Bend the line through it.
        case detour(seconds: Double)
        /// Bend the line through it and out the far side, via a point that
        /// stops it retracing itself.
        case loop(seconds: Double, via: GeoPoint)
        /// Dead end, but a short one.
        case spur(SpurInfo)
        case skip(reason: String)
    }

    /// Decides what to do about one place between two points on the route.
    ///
    /// `baselineSeconds` is how long that stretch takes without it, which
    /// is what the extra time is measured against.
    static func decide(_ highlight: Highlight,
                       between from: GeoPoint,
                       and to: GeoPoint,
                       offRoute: Double,
                       baselineSeconds: Double,
                       mode: TravelMode,
                       style: RouteStyle?,
                       budget: Double? = nil) async -> Decision {

        if offRoute <= Tuning.visible { return .driveBy }

        let allowance = budget ?? Tuning.budget(forLegSeconds: baselineSeconds)
        let place = highlight.point

        guard let toward = await RoutePlanner.shared.leg(from: from, to: place, mode: mode, style: style),
              let onward = await RoutePlanner.shared.leg(from: place, to: to, mode: mode, style: style)
        else {
            return .skip(reason: "geen route naar dit punt")
        }

        let cost = toward.seconds + onward.seconds - baselineSeconds
        let shared = overlap(toward.line, onward.line)

        if shared < Tuning.spurOverlap {
            guard cost <= allowance else {
                return fallback(offRoute: offRoute, cost: cost, allowance: allowance, spur: nil)
            }
            return .detour(seconds: cost)
        }

        // Doubling back. Try to make a loop of it before giving up.
        if let loop = await findLoop(place: place,
                                     from: from, to: to,
                                     toward: toward,
                                     baselineSeconds: baselineSeconds,
                                     allowance: allowance,
                                     mode: mode, style: style) {
            return loop
        }

        let oneWay = min(toward.metres, onward.metres)
        let info = SpurInfo(oneWayMetres: oneWay, extraSeconds: cost, overlap: shared)

        if oneWay <= Tuning.acceptableSpurMetres, cost <= allowance {
            return .spur(info)
        }
        return fallback(offRoute: offRoute, cost: cost, allowance: allowance, spur: info)
    }

    /// Looks for a way out the other side.
    ///
    /// First it asks MapKit for alternatives on the way back, which
    /// sometimes hands over a different road for nothing. Failing that it
    /// invents via points at right angles to the onward direction, at
    /// growing distances, and keeps the cheapest that stops the two legs
    /// sharing tarmac.
    private static func findLoop(place: GeoPoint,
                                 from: GeoPoint,
                                 to: GeoPoint,
                                 toward: RoutePlanner.SimpleLeg,
                                 baselineSeconds: Double,
                                 allowance: Double,
                                 mode: TravelMode,
                                 style: RouteStyle?) async -> Decision? {

        let alternatives = await RoutePlanner.shared.alternates(from: place, to: to, mode: mode, style: style)
        for option in alternatives.sorted(by: { $0.seconds < $1.seconds }) {
            let cost = toward.seconds + option.seconds - baselineSeconds
            guard cost <= allowance else { continue }
            if overlap(toward.line, option.line) < Tuning.spurOverlap {
                return .detour(seconds: cost)
            }
        }

        let axis = Geo.bearing(from: place, to: to)
        var best: (seconds: Double, via: GeoPoint)?

        for probe in Tuning.loopProbeMetres {
            for sideways in [axis + 90, axis - 90] {
                let via = Geo.destination(
                    from: Geo.destination(from: place, bearingDegrees: axis, metres: probe * 0.6),
                    bearingDegrees: sideways,
                    metres: probe
                )
                guard let middle = await RoutePlanner.shared.leg(from: place, to: via, mode: mode, style: style),
                      let end = await RoutePlanner.shared.leg(from: via, to: to, mode: mode, style: style)
                else { continue }

                let cost = toward.seconds + middle.seconds + end.seconds - baselineSeconds
                guard cost <= allowance else { continue }

                let back = middle.line + end.line.dropFirst()
                guard overlap(toward.line, back) < Tuning.spurOverlap else { continue }

                if best == nil || cost < best!.seconds { best = (cost, via) }
            }
            // Nearer via points are always cheaper, so stop at the first
            // distance that produced anything.
            if best != nil { break }
        }

        guard let winner = best else { return nil }
        return .loop(seconds: winner.seconds, via: winner.via)
    }

    /// The detour does not fit. Speak it in passing if you can see it at
    /// all, otherwise leave it out and say why.
    private static func fallback(offRoute: Double,
                                 cost: Double,
                                 allowance: Double,
                                 spur: SpurInfo?) -> Decision {
        if offRoute <= Tuning.visible { return .driveBy }
        if let spur {
            let km = String(format: "%.1f", spur.oneWayMetres / 1000)
            return .skip(reason: "doodlopend, 2 × \(km) km")
        }
        let minutes = Int((cost / 60).rounded())
        let cap = Int((allowance / 60).rounded())
        return .skip(reason: "omweg \(minutes) min, budget \(cap) min")
    }
}

// ── Applying a decision ───────────────────────────────────────────────

extension Placement {
    mutating func apply(_ decision: RouteShaper.Decision) {
        switch decision {
        case .driveBy:
            role = .driveBy
            detourSeconds = nil
            spur = nil
            note = nil
        case .detour(let seconds):
            role = .detour
            detourSeconds = seconds
            spur = nil
            note = nil
        case .loop(let seconds, _):
            role = .detour
            detourSeconds = seconds
            spur = nil
            note = "lus"
        case .spur(let info):
            role = .detour
            detourSeconds = info.extraSeconds
            spur = info
            note = nil
        case .skip(let reason):
            role = .skipped
            detourSeconds = nil
            note = reason
        }
    }
}
