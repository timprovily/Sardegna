import Foundation
import Combine
import MapKit

/// Builds a route from points you picked, in the style you asked for.
///
/// The search has two halves. First it asks MapKit for the direct route and
/// its alternatives. Then, for the styles that want twisty roads, it makes
/// up more candidates: it pushes a waypoint sideways off the direct line —
/// five, twelve, twenty kilometres out, either side — and routes through
/// it. Sardinia's interior is where the good roads are, and a detour into
/// the hills is how you get sent down them.
///
/// Every candidate is then scored, and the best one for the chosen style
/// wins. Nothing here promises a beautiful road; it promises the curviest
/// road MapKit was willing to offer inside the time you allowed.
@MainActor
final class RouteBuilder: ObservableObject {

    struct Progress {
        var message: String
        var fraction: Double
    }

    struct Candidate {
        var line: [GeoPoint]
        var seconds: Double
        var metres: Double
        var curviness: Double

        var averageSpeedKmh: Double {
            Curviness.averageSpeedKmh(distance: metres, seconds: seconds)
        }
    }

    @Published private(set) var progress: Progress?
    @Published private(set) var lastError: String?

    private let enrichment: EnrichmentService
    private var cancelled = false

    init(enrichment: EnrichmentService) {
        self.enrichment = enrichment
    }

    func cancel() { cancelled = true }

    // ── The whole job ─────────────────────────────────────────────────

    /// Points is start, any stops you added, then the finish.
    func build(points: [GeoPoint],
               style: RouteStyle,
               travelMode: TravelMode.ID,
               name: String,
               language: Language,
               useIntelligence: IntelligenceService?) async -> Route? {
        guard points.count >= 2 else {
            lastError = language == .nl
                ? "Zet minstens een startpunt en een eindpunt op de kaart."
                : "Put at least a start and a finish on the map."
            return nil
        }

        cancelled = false
        lastError = nil
        let mode = TravelMode.of(travelMode)

        // ── Find a line ───────────────────────────────────────────────
        progress = Progress(
            message: Strings.text(.buildRouting, language),
            fraction: 0.05
        )

        var candidates = await route(through: points, style: style, mode: mode)

        if style.detourAttempts > 0, !cancelled {
            let detours = detourPoints(between: points, attempts: style.detourAttempts)
            for (index, detour) in detours.enumerated() {
                if cancelled { break }
                progress = Progress(
                    message: Strings.text(.buildTrying, language),
                    fraction: 0.05 + 0.5 * (Double(index) / Double(max(1, detours.count)))
                )
                // Slot the detour in the middle of what you asked for, so
                // your own stops are still visited in order.
                var viaPoints = points
                viaPoints.insert(detour, at: points.count / 2)
                candidates += await route(through: viaPoints, style: style, mode: mode)
            }
        }

        guard !candidates.isEmpty else {
            progress = nil
            lastError = Strings.text(.errorRouting, language)
            return nil
        }

        guard let winner = pick(from: candidates, style: style) else {
            progress = nil
            lastError = Strings.text(.errorRouting, language)
            return nil
        }

        // ── Find things to say ────────────────────────────────────────
        let highlights = await HighlightFinder.find(
            along: winner.line,
            mode: mode,
            language: language,
            enrichment: enrichment,
            useIntelligence: useIntelligence,
            onProgress: { [weak self] fraction, message in
                self?.progress = Progress(message: message, fraction: 0.55 + fraction * 0.4)
            },
            isCancelled: { [weak self] in self?.cancelled ?? false }
        )

        // ── Assemble ──────────────────────────────────────────────────
        progress = Progress(message: Strings.text(.importLocating, language), fraction: 0.97)

        let km = Int((winner.metres / 1000).rounded())
        let minutes = Int((winner.seconds / 60).rounded())

        var route = Route(
            id: "made-\(Int(Date().timeIntervalSince1970))",
            name: LocalizedText(both: name.isEmpty ? Strings.text(.buildUntitled, language) : name),
            region: LocalizedText(nl: "Eigen route", en: "Your route"),
            summary: LocalizedText(both: summaryText(
                style: style, mode: mode, km: km,
                places: highlights.count, curviness: winner.curviness,
                language: language
            )),
            distanceKm: km,
            durationMinutes: max(minutes, Int((Double(km) / mode.typicalSpeedKmh * 60).rounded())),
            character: LocalizedText(both: "\(style.label(language)) · \(mode.label[language])"),
            bestTime: LocalizedText(both: "—"),
            waypoints: Geo.thinEvenly(winner.line, to: 24),
            highlights: highlights,
            dining: [],
            geometry: Geo.thinEvenly(winner.line, to: 600),
            custom: true,
            travelMode: mode.id,
            routeStyle: style,
            sourceLanguage: language
        )

        if let midpoint = route.midpoint,
           let place = await HighlightFinder.lookupRegion(midpoint, language: language) {
            route.place = place
            if let region = place.region { route.region = LocalizedText(both: region) }
        }

        progress = nil
        return route
    }

    // ── Candidates ────────────────────────────────────────────────────

    /// Routes through a list of points and returns every alternative MapKit
    /// offered, each measured.
    private func route(through points: [GeoPoint],
                       style: RouteStyle,
                       mode: TravelMode) async -> [Candidate] {
        guard points.count >= 2 else { return [] }

        // One candidate per alternative on the first leg; the remaining legs
        // are appended to all of them. Chaining every combination would be
        // exponential for no real gain — the character of a route is set by
        // its longest leg.
        var lines: [[GeoPoint]] = []
        var seconds: [Double] = []
        var metres: [Double] = []

        for index in 0..<(points.count - 1) {
            if cancelled { return [] }
            let legs = await self.legs(
                from: points[index], to: points[index + 1],
                style: style, mode: mode,
                wantsAlternatives: index == 0
            )
            guard !legs.isEmpty else { continue }

            if lines.isEmpty {
                for leg in legs {
                    lines.append(leg.line)
                    seconds.append(leg.seconds)
                    metres.append(leg.metres)
                }
            } else {
                guard let leg = legs.first else { continue }
                for i in lines.indices {
                    lines[i] += leg.line.dropFirst()
                    seconds[i] += leg.seconds
                    metres[i] += leg.metres
                }
            }
        }

        return lines.indices.map { i in
            Candidate(
                line: lines[i],
                seconds: seconds[i],
                metres: metres[i],
                curviness: Curviness.of(lines[i])
            )
        }
    }

    private struct Leg {
        var line: [GeoPoint]
        var seconds: Double
        var metres: Double
    }

    private func legs(from: GeoPoint,
                      to: GeoPoint,
                      style: RouteStyle,
                      mode: TravelMode,
                      wantsAlternatives: Bool) async -> [Leg] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        request.transportType = mode.directionsTransportType(
            legLengthMetres: Geo.distance(from, to)
        )
        request.requestsAlternateRoutes = wantsAlternatives

        // The only real lever Apple gives us, and only from iOS 18. Written
        // with a leading dot so the enum never has to be named — that type
        // does not exist on older SDKs.
        if #available(iOS 18.0, *), style.avoidsHighways {
            request.highwayPreference = .avoid
            request.tollPreference = .avoid
        }

        guard let response = try? await MKDirections(request: request).calculate() else {
            return []
        }

        return response.routes.map { mkRoute in
            Leg(
                line: mkRoute.polyline.geoPoints,
                seconds: mkRoute.expectedTravelTime,
                metres: mkRoute.distance
            )
        }
    }

    /// Points off to the side of the direct line, to route through.
    ///
    /// Alternating left and right of the midpoint, at growing distances.
    /// Most will come back as nonsense or fail outright — there is no road
    /// there, or it doubles back — and that is fine: they are candidates,
    /// and the scoring throws away what does not earn its extra time.
    private func detourPoints(between points: [GeoPoint], attempts: Int) -> [GeoPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        let midpoint = GeoPoint(
            lat: (first.lat + last.lat) / 2,
            lon: (first.lon + last.lon) / 2
        )
        let axis = Geo.bearing(from: first, to: last)
        let span = Geo.distance(first, last)
        // Scaled to the trip: a ten-kilometre detour is a big deal on a
        // thirty-kilometre run and nothing at all on a two-hundred.
        let offsets = [0.10, 0.20, 0.32, 0.45].map { $0 * span }

        var result: [GeoPoint] = []
        for (index, offset) in offsets.enumerated() {
            for side in [-90.0, 90.0] {
                guard result.count < attempts else { return result }
                // Alternate which side goes first, so a small budget still
                // tries both.
                let bearing = axis + (index.isMultiple(of: 2) ? side : -side)
                result.append(
                    Geo.destination(from: midpoint, bearingDegrees: bearing, metres: offset)
                )
            }
        }
        return result
    }

    // ── Scoring ───────────────────────────────────────────────────────

    /// Picks the candidate that best fits the style.
    ///
    /// The fastest route sets the clock everything else is judged against.
    /// A candidate outside the style's time budget is dropped outright
    /// rather than penalised — past a point, no amount of scenery buys back
    /// two extra hours.
    private func pick(from candidates: [Candidate], style: RouteStyle) -> Candidate? {
        let sane = candidates.filter { $0.line.count > 2 && $0.seconds > 0 }
        guard !sane.isEmpty else { return nil }

        guard let quickest = sane.min(by: { $0.seconds < $1.seconds }) else { return nil }
        guard style != .fastest else { return quickest }

        let budget = quickest.seconds * style.timeBudget
        let affordable = sane.filter { $0.seconds <= budget }
        let pool = affordable.isEmpty ? [quickest] : affordable

        return pool.max { a, b in score(a, quickest: quickest, style: style)
                              < score(b, quickest: quickest, style: style) }
    }

    private func score(_ candidate: Candidate, quickest: Candidate, style: RouteStyle) -> Double {
        // Curviness normalised so a typical back road lands near 1.
        let curve = min(candidate.curviness / 250, 3.0)
        // How much of the time budget it spends, 0 at the fastest route and
        // 1 at the cap.
        let overrun = (candidate.seconds / quickest.seconds - 1)
            / max(0.01, style.timeBudget - 1)
        // A motorway gives itself away by its average speed, whatever the
        // preferences asked for.
        let motorwayPenalty = candidate.averageSpeedKmh > 80 ? 1.5 : 0

        return curve * style.curveWeight - overrun - motorwayPenalty
    }

    private func summaryText(style: RouteStyle,
                             mode: TravelMode,
                             km: Int,
                             places: Int,
                             curviness: Double,
                             language: Language) -> String {
        let character: String
        switch curviness {
        case ..<60: character = language == .nl ? "overwegend recht" : "mostly straight"
        case ..<160: character = language == .nl ? "licht glooiend" : "gently winding"
        case ..<320: character = language == .nl ? "bochtig" : "twisty"
        default: character = language == .nl ? "zeer bochtig" : "very twisty"
        }

        if language == .nl {
            return "Zelf uitgezette \(style.label(.nl).lowercased()) \(mode.label.nl.lowercased())route van \(km) kilometer, \(character), met \(places) \(places == 1 ? "plek" : "plekken") die de gids onderweg herkent."
        }
        return "Your own \(style.label(.en).lowercased()) \(mode.label.en.lowercased()) route of \(km) kilometres, \(character), with \(places) \(places == 1 ? "place" : "places") the guide recognises along the way."
    }
}
