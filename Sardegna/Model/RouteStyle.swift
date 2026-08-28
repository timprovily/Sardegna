import Foundation
import MapKit

/// How twisty a road you want between two points.
///
/// MapKit has no "curvy route" API — nobody's routing service really does,
/// because a routing graph knows how long a road takes, not how it feels to
/// ride. What it does give you is a handful of *alternatives* between the
/// same two points, plus (from iOS 18) a way to ask it to steer clear of
/// motorways and tolls.
///
/// So these are not four different routers. They are four different ways of
/// scoring the same set of candidates, plus, for the curvy settings, a
/// deliberate attempt to generate more candidates by routing through a
/// detour and seeing what comes back. Turning the dial up buys more
/// detours, more tolerance for extra time, and a heavier weight on bends.
enum RouteStyle: String, CaseIterable, Codable, Identifiable {
    case fastest
    case curvyLight
    case curvyMedium
    case curvyHeavy

    var id: String { rawValue }

    // ── Two questions, four answers ───────────────────────────────────
    //
    // The screen asks "fastest or twisty", and then "how twisty" — which is
    // how people actually decide. The four cases are the flat form of those
    // two questions, so the answer stores and reloads as one value.

    enum CurveLevel: String, CaseIterable, Identifiable {
        case light, medium, heavy
        var id: String { rawValue }

        var style: RouteStyle {
            switch self {
            case .light: return .curvyLight
            case .medium: return .curvyMedium
            case .heavy: return .curvyHeavy
            }
        }

        func label(_ language: Language) -> String {
            switch self {
            case .light: return language == .nl ? "Licht" : "Light"
            case .medium: return language == .nl ? "Middel" : "Medium"
            case .heavy: return language == .nl ? "Veel" : "Heavy"
            }
        }
    }

    var isCurvy: Bool { self != .fastest }

    var curveLevel: CurveLevel? {
        switch self {
        case .fastest: return nil
        case .curvyLight: return .light
        case .curvyMedium: return .medium
        case .curvyHeavy: return .heavy
        }
    }

    var symbol: String {
        self == .fastest ? "bolt.fill" : "arrow.triangle.turn.up.right.diamond.fill"
    }

    func label(_ language: Language) -> String {
        switch self {
        case .fastest:
            return language == .nl ? "Snelste" : "Fastest"
        case .curvyLight, .curvyMedium, .curvyHeavy:
            let level = curveLevel?.label(language).lowercased() ?? ""
            return language == .nl ? "Bochtig · \(level)" : "Twisty · \(level)"
        }
    }

    func explanation(_ language: Language) -> String {
        switch self {
        case .fastest:
            return language == .nl
                ? "De route die Apple Kaarten zelf zou kiezen: kortste rijtijd, snelweg als dat sneller is."
                : "The route Apple Maps would pick itself: shortest driving time, motorway where that is quicker."
        case .curvyLight:
            return language == .nl
                ? "Mijdt snelweg en tol en pakt de aardigste van de alternatieven. Hooguit een kwartier extra op een uur rijden."
                : "Avoids motorway and tolls and takes the nicer of the alternatives. At most a quarter more than the quick way."
        case .curvyMedium:
            return language == .nl
                ? "Probeert een paar omwegen door het achterland en houdt de bochtigste. Reken op de helft meer rijtijd."
                : "Tries a few detours through the back country and keeps the curviest. Expect half again the driving time."
        case .curvyHeavy:
            return language == .nl
                ? "Gaat op zoek naar wat er te vinden is: negen omwegen, en alles tot ruim twee keer de snelste rijtijd telt mee. Voor als de weg het doel is."
                : "Goes looking: nine detours, and anything up to well over twice the quick time is fair game. For when the road is the point."
        }
    }

    /// How much longer than the fastest route this setting will tolerate.
    /// A cap rather than a target: a beautiful road you never reach before
    /// dark is not the better road.
    var timeBudget: Double {
        switch self {
        case .fastest: return 1.0
        case .curvyLight: return 1.25
        case .curvyMedium: return 1.6
        case .curvyHeavy: return 2.4
        }
    }

    /// How hard curviness counts against travel time when scoring. Zero
    /// means "only the clock matters".
    var curveWeight: Double {
        switch self {
        case .fastest: return 0
        case .curvyLight: return 0.8
        case .curvyMedium: return 1.5
        case .curvyHeavy: return 2.5
        }
    }

    var avoidsHighways: Bool { isCurvy }

    /// How many detour candidates to generate. Each one is an extra routing
    /// request, so this is also a rough measure of how long the search
    /// takes.
    var detourAttempts: Int {
        switch self {
        case .fastest: return 0
        case .curvyLight: return 2
        case .curvyMedium: return 5
        case .curvyHeavy: return 9
        }
    }
}

/// Measures how much a road actually bends.
///
/// A motorway turns perhaps twenty degrees over a kilometre; the SS125
/// through the Supramonte turns several hundred. That gap is wide enough
/// that a single number separates the two reliably, which is what makes
/// scoring alternatives possible at all.
enum Curviness {

    /// Degrees of direction change per kilometre.
    ///
    /// Sampled at a fixed spacing rather than per vertex, because MapKit's
    /// lines are far denser on a hairpin than on a straight — counting
    /// per-vertex would score the same road differently depending on how
    /// finely it happened to be drawn.
    static func of(_ line: [GeoPoint], sampleMetres: Double = 60) -> Double {
        let sampled = Geo.sample(line, spacingMetres: sampleMetres)
        guard sampled.count > 2 else { return 0 }

        let kilometres = Geo.length(of: sampled) / 1000
        guard kilometres > 0.1 else { return 0 }

        var total = 0.0
        for i in 1..<(sampled.count - 1) {
            let incoming = Geo.bearing(from: sampled[i - 1], to: sampled[i])
            let outgoing = Geo.bearing(from: sampled[i], to: sampled[i + 1])
            let delta = abs(Geo.bearingDelta(from: incoming, to: outgoing))
            // A near-reversal is almost always a GPS-shaped artefact of the
            // line doubling back at a junction, not a corner you ride.
            if delta < 150 { total += delta }
        }
        return total / kilometres
    }

    /// Rough average speed, which is the cheapest motorway detector there
    /// is: no road that averages ninety is a back road.
    static func averageSpeedKmh(distance: Double, seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        return (distance / seconds) * 3.6
    }
}
