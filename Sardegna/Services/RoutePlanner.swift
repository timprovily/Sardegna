import Foundation
import MapKit

/// Which way a manoeuvre bends, worked out from the road geometry rather
/// than read out of a sentence.
///
/// MapKit hands back an instruction already written in a human language —
/// which is excellent when that language is the one the app is set to, and
/// useless when it is not, because MapKit localises against the *device*
/// and this app carries its own language setting. The angle between the
/// road you are on and the road you are joining is language-free, so it is
/// what the app's own phrasing and its arrow are built from.
enum TurnKind: String, Codable {
    case depart, arrive
    case uturn
    case sharpLeft, left, slightLeft
    case straight
    case slightRight, right, sharpRight
    case roundabout

    /// Thresholds in degrees. A road that bends thirty degrees is not a
    /// turn you need telling about; one that bends sixty is.
    static func from(bearingDelta delta: Double) -> TurnKind {
        let magnitude = abs(delta)
        if magnitude > 160 { return .uturn }
        if magnitude < 18 { return .straight }
        let left = delta < 0
        if magnitude < 45 { return left ? .slightLeft : .slightRight }
        if magnitude < 115 { return left ? .left : .right }
        return left ? .sharpLeft : .sharpRight
    }

    /// Whether this is a decision worth saying out loud. "Straight on" is
    /// not an instruction, it is the absence of one — and on a road like
    /// the SS125 or the SP105, MapKit produces a step at every name change
    /// and every long bend. Dropping those is most of the difference
    /// between a guide and a chatterbox.
    var isRealDecision: Bool {
        switch self {
        // "Straight on" is the absence of an instruction. So, at the other
        // end, is "set off" — announcing it at three hundred metres would
        // mean being told to depart while you are still standing at the
        // start.
        case .straight, .depart: return false
        default: return true
        }
    }

    var isLeft: Bool {
        switch self {
        case .uturn, .sharpLeft, .left, .slightLeft: return true
        default: return false
        }
    }

    /// The SF Symbol drawn in the manoeuvre banner.
    var symbol: String {
        switch self {
        case .depart: return "location.north.line.fill"
        case .arrive: return "flag.checkered"
        case .uturn: return "arrow.uturn.left"
        case .sharpLeft: return "arrow.turn.up.left"
        case .left: return "arrow.turn.up.left"
        case .slightLeft: return "arrow.up.left"
        case .straight: return "arrow.up"
        case .slightRight: return "arrow.up.right"
        case .right: return "arrow.turn.up.right"
        case .sharpRight: return "arrow.turn.up.right"
        case .roundabout: return "arrow.triangle.turn.up.right.circle"
        }
    }

    /// The app's own phrasing, used whenever MapKit's sentence is in the
    /// wrong language.
    func sentence(_ language: Language) -> String {
        if language == .nl {
            switch self {
            case .depart: return "vertrek"
            case .arrive: return "je bent op de bestemming"
            case .uturn: return "keer om"
            case .sharpLeft: return "sla scherp linksaf"
            case .left: return "sla linksaf"
            case .slightLeft: return "houd links aan"
            case .straight: return "rijd rechtdoor"
            case .slightRight: return "houd rechts aan"
            case .right: return "sla rechtsaf"
            case .sharpRight: return "sla scherp rechtsaf"
            case .roundabout: return "neem de rotonde"
            }
        }
        switch self {
        case .depart: return "set off"
        case .arrive: return "you have arrived"
        case .uturn: return "make a U-turn"
        case .sharpLeft: return "turn sharp left"
        case .left: return "turn left"
        case .slightLeft: return "bear left"
        case .straight: return "go straight ahead"
        case .slightRight: return "bear right"
        case .right: return "turn right"
        case .sharpRight: return "turn sharp right"
        case .roundabout: return "take the roundabout"
        }
    }

    /// Two or three words for the banner, read at a glance rather than
    /// heard once in passing.
    func banner(_ language: Language) -> String {
        if language == .nl {
            switch self {
            case .depart: return "Vertrek"
            case .arrive: return "Bestemming"
            case .uturn: return "Keren"
            case .sharpLeft: return "Scherp linksaf"
            case .left: return "Linksaf"
            case .slightLeft: return "Links aanhouden"
            case .straight: return "Rechtdoor"
            case .slightRight: return "Rechts aanhouden"
            case .right: return "Rechtsaf"
            case .sharpRight: return "Scherp rechtsaf"
            case .roundabout: return "Rotonde"
            }
        }
        switch self {
        case .depart: return "Set off"
        case .arrive: return "Destination"
        case .uturn: return "Make a U-turn"
        case .sharpLeft: return "Sharp left"
        case .left: return "Turn left"
        case .slightLeft: return "Keep left"
        case .straight: return "Straight on"
        case .slightRight: return "Keep right"
        case .right: return "Turn right"
        case .sharpRight: return "Sharp right"
        case .roundabout: return "Roundabout"
        }
    }
}

struct ManeuverStep: Codable, Hashable {
    var point: GeoPoint
    var turn: TurnKind
    /// MapKit's own sentence, already localised — but to the *device's*
    /// language, which is why `deviceLanguage` is recorded alongside it.
    var appleInstruction: String
    var deviceLanguage: String
    /// Metres from the previous manoeuvre to this one, used to suppress
    /// the advance warning when turns come thick and fast.
    var gapFromPrevious: Double

    var isArrival: Bool { turn == .arrive }

    /// What to actually say.
    ///
    /// MapKit's sentence is richer — it names the road you are joining —
    /// so it wins whenever it is in the right language. Otherwise the
    /// app's own phrasing takes over, which never names the road but is
    /// at least in the language the driver chose.
    func spokenSentence(_ language: Language) -> String {
        if deviceLanguage.hasPrefix(language.rawValue), !appleInstruction.isEmpty {
            return appleInstruction
        }
        return turn.sentence(language)
    }

    func bannerText(_ language: Language) -> String {
        if deviceLanguage.hasPrefix(language.rawValue), !appleInstruction.isEmpty {
            return appleInstruction
        }
        return turn.banner(language)
    }
}

/// A road-snapped line plus the manoeuvres along it.
struct RouteGeometry: Codable {
    var points: [GeoPoint]
    var steps: [ManeuverStep]
    var travelTimeSeconds: Double
    var distanceMetres: Double

    enum Quality: String, Codable {
        /// Nothing but the coarse waypoints or the imported GPX track.
        /// The map still draws, the stories still play, the spoken turns
        /// are missing.
        case skeleton
        /// Snapped to real roads by MapKit, with manoeuvres.
        case routed
    }

    var quality: Quality = .routed

    static func skeleton(_ points: [GeoPoint]) -> RouteGeometry {
        RouteGeometry(
            points: points,
            steps: [],
            travelTimeSeconds: 0,
            distanceMetres: Geo.length(of: points),
            quality: .skeleton
        )
    }
}

/// Turns a list of waypoints into a line over real roads.
///
/// MapKit routes between exactly two points — there is no waypoint list in
/// `MKDirections.Request` the way OSRM took one — so a route with a dozen
/// waypoints becomes a dozen requests chained end to end. That is fine, and
/// arguably better: each leg is short enough that Apple returns a proper
/// manoeuvre list rather than summarising, and a leg that fails leaves the
/// rest of the route intact.
///
/// The result is cached on disk, so the second time you drive a route it
/// needs no connection at all — the same promise the web version made.
actor RoutePlanner {

    static let shared = RoutePlanner()

    /// Apple throttles routing requests, and a burst is exactly what a
    /// twelve-leg route looks like. A short pause between legs keeps well
    /// inside what the service tolerates.
    private let legSpacing: Duration = .milliseconds(250)

    func geometry(for route: Route, forceRefresh: Bool = false) async -> RouteGeometry {
        let key = cacheKey(for: route)
        if !forceRefresh, let cached = readCache(key) {
            return cached
        }

        do {
            let planned = try await plan(route)
            writeCache(key, planned)
            return planned
        } catch {
            Log.warn("Routing failed for \(route.id): \(error.localizedDescription)")
            return .skeleton(route.skeleton)
        }
    }

    /// Routes from a position through a list of points. Used when a
    /// highlight is skipped, and when you have wandered off and need
    /// picking up again. Deliberately never cached: this is a one-off
    /// personal detour, and writing it over the stored route would hand
    /// the shortcut to every future drive.
    func detour(from origin: GeoPoint,
                through points: [GeoPoint],
                mode: TravelMode,
                style: RouteStyle? = nil) async -> RouteGeometry? {
        let all = [origin] + points
        guard all.count >= 2 else { return nil }
        let trimmed = all.count > 12
            ? [all[0]] + Geo.thinEvenly(Array(all.dropFirst().dropLast()), to: 9) + [all[all.count - 1]]
            : all
        return try? await chain(trimmed, mode: mode, style: style)
    }

    // ── Single legs, for weighing up a detour ─────────────────────────

    /// A stretch of road with nothing but its shape and its cost. Used by
    /// `RouteShaper` to work out what a place would add to the route
    /// before anything is committed to.
    struct SimpleLeg {
        var line: [GeoPoint]
        var seconds: Double
        var metres: Double
    }

    /// Kept small and separate from the geometry cache: these are throwaway
    /// questions asked while editing, not routes anyone drives.
    private var legCache: [String: SimpleLeg] = [:]

    func leg(from: GeoPoint, to: GeoPoint, mode: TravelMode, style: RouteStyle?) async -> SimpleLeg? {
        let key = String(format: "%.5f,%.5f>%.5f,%.5f|%@|%@",
                         from.lat, from.lon, to.lat, to.lon,
                         mode.id, style?.rawValue ?? "plain")
        if let hit = legCache[key] { return hit }

        guard let raw = try? await routeLeg(from: from, to: to, mode: mode, style: style) else {
            return nil
        }
        let simple = SimpleLeg(line: raw.points, seconds: raw.travelTime, metres: raw.distance)
        legCache[key] = simple
        try? await Task.sleep(for: legSpacing)
        return simple
    }

    /// Every alternative Apple is willing to offer between two points.
    /// Sometimes the way back is a different road for nothing, which is the
    /// cheapest possible way to turn a dead end into a loop.
    func alternates(from: GeoPoint, to: GeoPoint, mode: TravelMode, style: RouteStyle?) async -> [SimpleLeg] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        request.transportType = mode.directionsTransportType(
            legLengthMetres: Geo.distance(from, to)
        )
        request.requestsAlternateRoutes = true
        if #available(iOS 18.0, *), style?.avoidsHighways == true {
            request.highwayPreference = .avoid
            request.tollPreference = .avoid
        }
        guard let response = try? await MKDirections(request: request).calculate() else { return [] }
        try? await Task.sleep(for: legSpacing)
        return response.routes.map {
            SimpleLeg(line: $0.polyline.geoPoints,
                      seconds: $0.expectedTravelTime,
                      metres: $0.distance)
        }
    }

    func clearLegCache() { legCache.removeAll() }

    // ── Planning ──────────────────────────────────────────────────────

    private func plan(_ route: Route) async throws -> RouteGeometry {
        var points = route.waypoints
        // A dense imported track would mean hundreds of legs. Thin it to
        // something that still describes the shape but routes in a dozen
        // requests.
        if points.count > 14 {
            points = [points[0]] + Geo.thinEvenly(Array(points.dropFirst().dropLast()), to: 12) + [points[points.count - 1]]
        }
        return try await chain(points, mode: route.mode, style: route.routeStyle)
    }

    private func chain(_ points: [GeoPoint],
                       mode: TravelMode,
                       style: RouteStyle? = nil) async throws -> RouteGeometry {
        guard points.count >= 2 else { throw PlannerError.notEnoughPoints }

        var line: [GeoPoint] = []
        var rawSteps: [(point: GeoPoint, instruction: String)] = []
        var totalTime = 0.0
        var totalDistance = 0.0
        var anyLegSucceeded = false

        for index in 0..<(points.count - 1) {
            let from = points[index]
            let to = points[index + 1]

            do {
                let leg = try await routeLeg(from: from, to: to, mode: mode, style: style)
                anyLegSucceeded = true
                totalTime += leg.travelTime
                totalDistance += leg.distance

                // The first point of a leg repeats the last point of the
                // previous one; drop it so the line has no duplicates.
                let legPoints = line.isEmpty ? leg.points : Array(leg.points.dropFirst())
                line.append(contentsOf: legPoints)
                rawSteps.append(contentsOf: leg.steps)
            } catch {
                // One dead leg should not cost you the whole route. Bridge
                // it with a straight line and carry on — the stories along
                // that stretch still work, only the turns are missing.
                Log.warn("Leg \(index) failed: \(error.localizedDescription)")
                if line.isEmpty { line.append(from) }
                line.append(to)
                totalDistance += Geo.distance(from, to)
            }

            try? await Task.sleep(for: legSpacing)
        }

        guard anyLegSucceeded else { throw PlannerError.allLegsFailed }

        return RouteGeometry(
            points: line,
            steps: buildSteps(rawSteps, along: line),
            travelTimeSeconds: totalTime,
            distanceMetres: totalDistance,
            quality: .routed
        )
    }

    private struct Leg {
        var points: [GeoPoint]
        var steps: [(point: GeoPoint, instruction: String)]
        var travelTime: Double
        var distance: Double
    }

    private func routeLeg(from: GeoPoint,
                          to: GeoPoint,
                          mode: TravelMode,
                          style: RouteStyle? = nil) async throws -> Leg {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        request.transportType = mode.directionsTransportType(
            legLengthMetres: Geo.distance(from, to)
        )
        request.requestsAlternateRoutes = false

        // A route that was chosen for being twisty must stay twisty. Its
        // waypoints pin the overall shape, but between two of them MapKit
        // would happily rejoin the motorway unless told otherwise.
        if #available(iOS 18.0, *), style?.avoidsHighways == true {
            request.highwayPreference = .avoid
            request.tollPreference = .avoid
        }

        let response = try await MKDirections(request: request).calculate()
        guard let mkRoute = response.routes.first else { throw PlannerError.noRoute }

        let steps: [(GeoPoint, String)] = mkRoute.steps.compactMap { step in
            guard let coordinate = step.polyline.firstCoordinate else { return nil }
            return (GeoPoint(coordinate), step.instructions)
        }

        return Leg(
            points: mkRoute.polyline.geoPoints,
            steps: steps,
            travelTime: mkRoute.expectedTravelTime,
            distance: mkRoute.distance
        )
    }

    /// Turns MapKit's raw step list into the manoeuvres worth announcing.
    ///
    /// Each step's turn is measured from the line itself: the bearing over
    /// the eighty metres before the manoeuvre against the bearing over the
    /// eighty metres after it. Short samples pick up noise from a single
    /// wobbly vertex; long ones smooth a real corner away.
    private func buildSteps(_ raw: [(point: GeoPoint, instruction: String)],
                            along line: [GeoPoint]) -> [ManeuverStep] {
        guard line.count > 1 else { return [] }
        let deviceLanguage = Locale.preferredLanguages.first?.lowercased() ?? "en"

        var built: [ManeuverStep] = []
        var previousPoint: GeoPoint?

        for (offset, entry) in raw.enumerated() {
            let index = Geo.nearestIndex(entry.point, line).index
            let isFirst = offset == 0
            let isLast = offset == raw.count - 1

            let turn: TurnKind
            if isLast {
                turn = .arrive
            } else if isFirst && built.isEmpty {
                turn = .depart
            } else {
                turn = TurnKind.from(bearingDelta: bendAt(index: index, in: line))
            }

            // "Straight on" is not an instruction. The arrival and the
            // departure always stay.
            guard turn.isRealDecision else { continue }

            let gap = previousPoint.map { Geo.distance($0, entry.point) } ?? .infinity
            // Two manoeuvres on top of each other are one manoeuvre that
            // MapKit split in two — a slip road onto a roundabout, say.
            if gap < 25, !built.isEmpty, turn != .arrive { continue }

            built.append(
                ManeuverStep(
                    point: entry.point,
                    turn: turn,
                    appleInstruction: entry.instruction,
                    deviceLanguage: deviceLanguage,
                    gapFromPrevious: gap
                )
            )
            previousPoint = entry.point
        }

        // A route with no junctions at all would otherwise leave the driver
        // with nothing; keep the arrival in that case.
        if built.isEmpty, let last = raw.last {
            built.append(
                ManeuverStep(
                    point: last.point,
                    turn: .arrive,
                    appleInstruction: last.instruction,
                    deviceLanguage: deviceLanguage,
                    gapFromPrevious: .infinity
                )
            )
        }
        return built
    }

    /// How sharply the line bends at a vertex, in degrees.
    private func bendAt(index: Int, in line: [GeoPoint], sampleMetres: Double = 80) -> Double {
        guard line.count > 2 else { return 0 }
        let before = walk(from: index, in: line, metres: sampleMetres, forward: false)
        let after = walk(from: index, in: line, metres: sampleMetres, forward: true)
        guard before != index, after != index else { return 0 }

        let incoming = Geo.bearing(from: line[before], to: line[index])
        let outgoing = Geo.bearing(from: line[index], to: line[after])
        return Geo.bearingDelta(from: incoming, to: outgoing)
    }

    private func walk(from index: Int, in line: [GeoPoint], metres: Double, forward: Bool) -> Int {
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

    enum PlannerError: Error {
        case notEnoughPoints
        case noRoute
        case allLegsFailed
    }

    // ── Disk cache ────────────────────────────────────────────────────
    //
    // Routing is the one part of a drive that needs a connection. Cached
    // per route and per travel mode, because the reverse of a road is
    // genuinely a different set of turns and a bike takes different ones
    // again.

    private func cacheKey(for route: Route) -> String {
        "\(route.id)--\(route.mode.id)--\(route.routeStyle?.rawValue ?? "plain")"
    }

    private var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("RouteGeometry", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func cacheURL(_ key: String) -> URL {
        let safe = key.replacingOccurrences(of: "/", with: "_")
        return cacheDirectory.appendingPathComponent("\(safe).json")
    }

    private func readCache(_ key: String) -> RouteGeometry? {
        guard let data = try? Data(contentsOf: cacheURL(key)),
              let decoded = try? JSONDecoder().decode(RouteGeometry.self, from: data),
              decoded.points.count > 2
        else { return nil }
        return decoded
    }

    private func writeCache(_ key: String, _ geometry: RouteGeometry) {
        guard geometry.quality == .routed, geometry.points.count > 2 else { return }
        guard let data = try? JSONEncoder().encode(geometry) else { return }
        try? data.write(to: cacheURL(key), options: .atomic)
    }

    /// Drops a cached line, so the next start recomputes it.
    func clearCache(for route: Route) {
        try? FileManager.default.removeItem(at: cacheURL(cacheKey(for: route)))
    }
}

// ── MapKit bridging ───────────────────────────────────────────────────

extension MKPolyline {
    var geoPoints: [GeoPoint] {
        guard pointCount > 0 else { return [] }
        var coordinates = [CLLocationCoordinate2D](
            repeating: CLLocationCoordinate2D(),
            count: pointCount
        )
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates.map(GeoPoint.init)
    }

    var firstCoordinate: CLLocationCoordinate2D? {
        guard pointCount > 0 else { return nil }
        var coordinate = CLLocationCoordinate2D()
        getCoordinates(&coordinate, range: NSRange(location: 0, length: 1))
        return coordinate
    }
}
