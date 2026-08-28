import Foundation
import CoreLocation

/// What the route does with a place, as opposed to what the guide says
/// about it.
///
/// Until now a highlight was implicitly a waypoint: the line was drawn
/// through every one of them. That is what produced both complaints — a
/// place two kilometres off the road that you never actually see, and a
/// place on a dead-end lane that you drive to and then drive back out of
/// along the same tarmac.
///
/// Separating the two fixes both. Most places want `driveBy`: leave the
/// road alone and say something as you pass. Only a few earn a bend in the
/// line.
enum HighlightRole: String, Codable, CaseIterable {
    /// The line goes through it, whatever that costs.
    case waypoint
    /// Close enough to the line already. Spoken in passing, route untouched.
    case driveBy
    /// Worth bending the line for, inside the time budget.
    case detour
    /// Left out. Stays in the list so it can be put back.
    case skipped

    func label(_ language: Language) -> String {
        switch (self, language) {
        case (.waypoint, .nl): return "Via dit punt"
        case (.driveBy, .nl):  return "Onderweg vertellen"
        case (.detour, .nl):   return "Omweg maken"
        case (.skipped, .nl):  return "Overslaan"
        case (.waypoint, _):   return "Route through"
        case (.driveBy, _):    return "Tell in passing"
        case (.detour, _):     return "Take the detour"
        case (.skipped, _):    return "Skip"
        }
    }

    var symbol: String {
        switch self {
        case .waypoint: return "point.topleft.down.to.point.bottomright.curvepath"
        case .driveBy:  return "speaker.wave.2"
        case .detour:   return "arrow.triangle.branch"
        case .skipped:  return "minus.circle"
        }
    }

    /// Does this role change the shape of the line?
    var shapesRoute: Bool { self == .waypoint || self == .detour }
}

/// Which side of the car a place passes on.
///
/// Worked out from the geometry — the sign of the cross product of the
/// direction of travel and the vector to the place — rather than from the
/// wording of the script. That is what makes a reversed route come out
/// right on its own: turn the line round and the bearing turns with it.
enum RoadSide: String, Codable {
    case left, right, ahead

    func spoken(_ language: Language) -> String {
        switch (self, language) {
        case (.left, .nl):  return "links"
        case (.right, .nl): return "rechts"
        case (.ahead, .nl): return "recht vooruit"
        case (.left, _):    return "on your left"
        case (.right, _):   return "on your right"
        case (.ahead, _):   return "straight ahead"
        }
    }

    var symbol: String {
        switch self {
        case .left:  return "arrow.turn.up.left"
        case .right: return "arrow.turn.up.right"
        case .ahead: return "arrow.up"
        }
    }
}

/// A dead-end limb: you drive to a place and come back over the same road.
struct SpurInfo: Codable, Hashable {
    /// One way, in metres.
    var oneWayMetres: Double
    /// Extra time over carrying straight on.
    var extraSeconds: Double
    /// How much of the shorter leg is shared tarmac, 0…1.
    var overlap: Double

    func label(_ language: Language) -> String {
        let km = Geo.formatDistance(oneWayMetres, language)
        return language == .nl ? "heen en terug, 2 × \(km)" : "there and back, 2 × \(km)"
    }
}

/// Where a place sits relative to the line the app has actually planned.
///
/// Recomputed every time the geometry changes; never stored in the route
/// files. A route file says where a place *is*, this says what that means
/// for today's line.
struct Placement: Codable, Hashable {
    var role: HighlightRole
    /// Metres travelled along the route before reaching it.
    var alongMetres: Double
    /// Perpendicular distance from the line.
    var offRouteMetres: Double
    var side: RoadSide
    /// Extra seconds this place costs the route, if it bends for it.
    var detourSeconds: Double?
    var spur: SpurInfo?
    /// Why it was left out, shown in the list and the banner.
    var note: String?

    /// Sits on the road for practical purposes.
    var isRoadside: Bool { offRouteMetres < Tuning.roadside }

    /// Close enough to see from the car.
    var isVisible: Bool { offRouteMetres <= Tuning.visible }

    /// The short status line in the points list.
    func status(_ language: Language) -> String {
        if let spur { return spur.label(language) }
        if role == .detour, let detourSeconds {
            let minutes = Int((detourSeconds / 60).rounded())
            return language == .nl ? "omweg \(minutes) min" : "detour \(minutes) min"
        }
        if isRoadside {
            return language == .nl
                ? "aan de weg, \(side.spoken(.nl))"
                : "roadside, \(side.spoken(.en))"
        }
        return "\(Geo.formatDistance(offRouteMetres, language)) \(side.spoken(language))"
    }
}

/// Every threshold in one place, so tuning does not mean hunting through
/// four files.
enum Tuning {

    // ── Corridor ──────────────────────────────────────────────────────

    /// Practically on the road.
    static var roadside: Double = 60

    /// Still visible from the car. Beyond this, a place has to earn its
    /// place by being worth a detour.
    static var visible: Double = 300

    // ── Detour budget ─────────────────────────────────────────────────

    static var maxDetourSeconds: Double = 8 * 60
    static var maxDetourFraction: Double = 0.20

    static func budget(forLegSeconds seconds: Double) -> Double {
        min(maxDetourSeconds, seconds * maxDetourFraction)
    }

    // ── Spurs and loops ───────────────────────────────────────────────

    /// Above this share of shared tarmac, the two legs are the same road.
    static var spurOverlap: Double = 0.60

    /// A short dead end is often worth it — a headland, a nuraghe up a
    /// lane. Beyond this, offer to skip instead.
    static var acceptableSpurMetres: Double = 2_000

    /// How far sideways to look for a via point that closes the loop.
    static var loopProbeMetres: [Double] = [1_000, 2_000, 3_000]

    // ── Announcing ────────────────────────────────────────────────────

    /// Start talking this many seconds of driving before the place.
    static var announceLeadSeconds: Double = 25
    static var announceMinimumLead: Double = 150
    static var announceMaximumLead: Double = 900
}
