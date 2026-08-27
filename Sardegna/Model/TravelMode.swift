import Foundation
import MapKit

/// How the guide behaves at different speeds.
///
/// Everything in this app was originally sized for a car at eighty
/// kilometres an hour. On a bicycle at twenty, or on foot at five, the
/// same numbers are wrong in every direction: a story that starts nine
/// hundred metres out finishes long before you arrive, a turn announced at
/// three hundred metres is announced a minute and a half early, and seven
/// minutes of silence is a long time when you're covering two kilometres
/// in it.
///
/// So rather than scaling one set of constants by speed, each mode carries
/// its own. They are derived from *time*, which is what actually matters:
/// roughly the same number of seconds between hearing about a place and
/// reaching it, whatever you are travelling on.
struct TravelMode: Identifiable, Hashable {
    typealias ID = String

    var id: ID
    var symbol: String
    var label: LocalizedText
    /// What Apple's routing is asked for.
    var transportType: MKDirectionsTransportType
    var typicalSpeedKmh: Double
    /// Metres from a place at which its story begins.
    var highlightRadius: Double
    /// Announce a turn at these distances, in metres, furthest first.
    var announceThresholds: [Double]
    /// Below this gap between manoeuvres, skip the advance warning.
    var minGapForAdvance: Double
    /// Never two instructions closer together than this.
    var cooldown: TimeInterval
    /// Minutes of silence before an island fact.
    var factInterval: Int
    /// Below this you count as stopped, so no filler.
    var movingThresholdKmh: Double
    /// How far off the line before the guide stops telling stories.
    var storyCorridor: Double
    /// How far off before "you're off the route".
    var offRouteThreshold: Double
    /// Whether asking for a twistier road makes sense. On a bike or on
    /// foot it does not: you are already off the main road, and a path is
    /// picked for where it goes rather than for how it bends.
    var supportsRouteStyle: Bool

    static let car = TravelMode(
        id: "car",
        symbol: "car.fill",
        label: LocalizedText(nl: "Auto", en: "Car"),
        transportType: .automobile,
        typicalSpeedKmh: 55,
        highlightRadius: 900,
        announceThresholds: [300, 40],
        minGapForAdvance: 450,
        cooldown: 7,
        factInterval: 7,
        movingThresholdKmh: 12,
        storyCorridor: 3000,
        offRouteThreshold: 70,
        supportsRouteStyle: true
    )

    /// A motorbike is not a fast car.
    ///
    /// You hear the guide through a helmet, you cannot glance at a screen,
    /// and you are wearing gloves — so every prompt comes earlier and the
    /// guide talks less. The stories start closer in as well: a rider is
    /// looking at the road surface, not out of the window at a hillside
    /// nine hundred metres away.
    static let motorcycle = TravelMode(
        id: "motor",
        symbol: "figure.outdoor.cycle",
        label: LocalizedText(nl: "Motor", en: "Motorcycle"),
        transportType: .automobile,
        typicalSpeedKmh: 60,
        highlightRadius: 700,
        // Earlier than the car, because a rider changes lane and gear
        // sooner and cannot re-read a banner.
        announceThresholds: [400, 60],
        minGapForAdvance: 500,
        // Longer silence between instructions: chatter in a helmet is
        // harder to ignore than chatter in a cabin.
        cooldown: 9,
        factInterval: 9,
        movingThresholdKmh: 12,
        storyCorridor: 2500,
        offRouteThreshold: 70,
        supportsRouteStyle: true
    )

    static let bike = TravelMode(
        id: "bike",
        symbol: "bicycle",
        label: LocalizedText(nl: "Fiets", en: "Bike"),
        // Real cycling directions, on cycle paths. Available since iOS 14 —
        // an earlier version of this app routed bikes as pedestrians, which
        // was simply a mistake.
        transportType: .cycling,
        typicalSpeedKmh: 18,
        // A quarter of the car figure: at 18 km/h that is still fifty
        // seconds of approach, which is about right for a story to land as
        // you arrive rather than long before.
        highlightRadius: 250,
        announceThresholds: [100, 25],
        minGapForAdvance: 150,
        cooldown: 5,
        // You cover far less ground per minute, so the same silence feels
        // much longer and the landscape changes more slowly.
        factInterval: 5,
        movingThresholdKmh: 4,
        // A cyclist on a parallel path is genuinely near the route; a car
        // three kilometres away is on a different road entirely.
        storyCorridor: 600,
        offRouteThreshold: 45,
        supportsRouteStyle: false
    )

    static let walk = TravelMode(
        id: "walk",
        symbol: "figure.walk",
        label: LocalizedText(nl: "Wandelen", en: "Walking"),
        transportType: .walking,
        typicalSpeedKmh: 4.5,
        // Close enough that you are looking at the thing while hearing
        // about it. At walking pace even 120 m is a minute and a half of
        // approach, which is long enough to forget what you were told.
        highlightRadius: 70,
        announceThresholds: [30, 10],
        minGapForAdvance: 80,
        cooldown: 4,
        factInterval: 4,
        movingThresholdKmh: 1.5,
        storyCorridor: 250,
        offRouteThreshold: 30,
        supportsRouteStyle: false
    )

    static let all: [TravelMode] = [.car, .motorcycle, .bike, .walk]
    static let defaultID: ID = "car"

    static func of(_ id: ID?) -> TravelMode {
        all.first { $0.id == id } ?? .car
    }

    var isTwoWheeledMotor: Bool { id == "motor" }
    var isBicycle: Bool { id == "bike" }

    /// Apple's routing refuses walking directions beyond roughly fifty
    /// kilometres. A very long walk therefore has to be routed some other
    /// way — the line is a compromise, but a line you can follow beats an
    /// error.
    func directionsTransportType(legLengthMetres: Double) -> MKDirectionsTransportType {
        if transportType == .walking && legLengthMetres > 45_000 {
            return .cycling
        }
        return transportType
    }

    // A mode is identified by its id, and two values carrying "car" are the
    // same mode. Written out because `MKDirectionsTransportType` is an
    // OptionSet that Apple never declared Hashable, which would otherwise
    // take the whole struct's synthesis down with it.
    static func == (lhs: TravelMode, rhs: TravelMode) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
