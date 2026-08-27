import Foundation
import CoreLocation

// The data model is a direct port of the route JSON the web app ships, so
// the eight existing route files drop in unchanged and any file you wrote
// by hand for that version still works here.

/// Every user-facing string in the route files carries both languages.
/// Imported and shared routes are built in one language and simply repeat
/// it in both slots — the UI says so rather than machine-translating.
struct LocalizedText: Codable, Hashable {
    var nl: String
    var en: String

    init(nl: String, en: String) {
        self.nl = nl
        self.en = en
    }

    init(both text: String) {
        self.nl = text
        self.en = text
    }

    subscript(_ language: Language) -> String {
        language == .nl ? nl : en
    }
}

struct GeoPoint: Codable, Hashable {
    var lat: Double
    var lon: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.lat = coordinate.latitude
        self.lon = coordinate.longitude
    }
}

/// Where a place's spoken text came from.
///
/// This exists to stop the guide reading the same thing twice. On the
/// bundled routes the script is hand-written, so the Wikipedia paragraph
/// that follows genuinely adds something. On an imported route the script
/// *is* the Wikipedia summary — so playing the Wikipedia summary after it
/// was the same text, twice, a minute apart.
enum ScriptSource: String, Codable {
    /// Written by hand for this app. The Wikipedia afterword adds to it.
    case handwritten
    /// Lifted from Wikipedia when the route was built.
    case wikipedia
    /// Rewritten on the phone from the Wikipedia material.
    case intelligence
}

/// A place the guide talks about.
struct Highlight: Codable, Identifiable, Hashable {
    var id: String
    var kind: String
    var lat: Double
    var lon: Double
    /// Metres from the place at which its story starts. Bundled routes
    /// carry a hand-tuned value per place; imported routes take the
    /// travel mode's default.
    var radius: Double
    var name: LocalizedText
    var wikipedia: LocalizedText?
    var script: LocalizedText
    /// Absent on everything written before this existed, which is exactly
    /// the hand-written set — so absent means hand-written.
    var scriptSource: ScriptSource?

    var point: GeoPoint { GeoPoint(lat: lat, lon: lon) }
    var coordinate: CLLocationCoordinate2D { point.coordinate }

    /// Whether a Wikipedia afterword would just repeat what was said.
    var scriptAlreadyFromWikipedia: Bool {
        scriptSource == .wikipedia || scriptSource == .intelligence
    }
}

/// A curated place to eat along the way.
struct DiningStop: Codable, Identifiable, Hashable {
    var id: String
    var meal: Meal
    var town: LocalizedText
    var lat: Double
    var lon: Double
    var name: LocalizedText
    var tip: LocalizedText
    var specialty: LocalizedText
    var price: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    enum Meal: String, Codable, CaseIterable {
        case breakfast, lunch, dinner

        var symbol: String {
            switch self {
            case .breakfast: return "cup.and.saucer.fill"
            case .lunch: return "fork.knife"
            case .dinner: return "moon.stars.fill"
            }
        }

        /// Fixed presentation order, whatever order the JSON happens to use.
        var sortOrder: Int {
            switch self {
            case .breakfast: return 0
            case .lunch: return 1
            case .dinner: return 2
            }
        }

        func label(_ language: Language) -> String {
            switch self {
            case .breakfast: return language == .nl ? "Ontbijt" : "Breakfast"
            case .lunch: return "Lunch"
            case .dinner: return language == .nl ? "Diner" : "Dinner"
            }
        }

        /// The meal window the given hour falls into, if any.
        static func current(at date: Date = Date(), calendar: Calendar = .current) -> Meal? {
            let hour = calendar.component(.hour, from: date)
            switch hour {
            case 6..<11: return .breakfast
            case 12..<15: return .lunch
            case 19..<22: return .dinner
            default: return nil
            }
        }
    }
}

/// Where a route is, so the home screen can group by country and region.
/// Looked up once on import and stored, never asked again.
struct Place: Codable, Hashable {
    var country: String?
    var countryCode: String?
    var region: String?
}

struct Route: Codable, Identifiable, Hashable {
    var id: String
    var name: LocalizedText
    var region: LocalizedText
    var summary: LocalizedText
    var distanceKm: Int
    var durationMinutes: Int
    var character: LocalizedText
    var bestTime: LocalizedText
    var waypoints: [GeoPoint]
    var highlights: [Highlight]
    var dining: [DiningStop]?

    // ── Set on imported and shared routes only ────────────────────────
    /// A dense line straight from the GPX file. Far better than the coarse
    /// waypoint skeleton, so it is drawn immediately while Apple's routing
    /// works out the real roads.
    var geometry: [GeoPoint]?
    var custom: Bool?
    var travelMode: TravelMode.ID?
    /// How this route was chosen, on routes the app built itself. Kept so
    /// that re-routing it later does not quietly put a scenic route back on
    /// the motorway.
    var routeStyle: RouteStyle?
    var sourceLanguage: Language?
    var place: Place?

    // ── Set on a shared route pulled from iCloud ──────────────────────
    var shared: Bool?
    var authorName: String?
    var publishedAt: Date?
    /// The CloudKit record this came from, so it can be updated or withdrawn.
    var cloudRecordName: String?

    // ── Set when driving a route the other way round ──────────────────
    var reversed: Bool?
    /// Points back at the original route, so expanded stories written for
    /// it are still found.
    var baseID: String?

    var isCustom: Bool { custom == true }
    var isShared: Bool { shared == true }
    var isReversed: Bool { reversed == true }
    var storyKeyID: String { baseID ?? id }

    var mode: TravelMode { TravelMode.of(travelMode) }

    var start: GeoPoint? { waypoints.first }
    var finish: GeoPoint? { waypoints.last }

    /// The line to draw before real routing lands: the imported track if
    /// there is one, otherwise the coarse waypoint skeleton.
    var skeleton: [GeoPoint] {
        if let geometry, geometry.count > 2 { return geometry }
        return waypoints
    }

    /// The middle of a route, which describes where it is far better than
    /// either end does.
    var midpoint: GeoPoint? {
        guard !waypoints.isEmpty else { return nil }
        return waypoints[waypoints.count / 2]
    }

    enum CodingKeys: String, CodingKey {
        case id, name, region, summary, distanceKm, durationMinutes
        case character, bestTime, waypoints, highlights, dining
        case geometry, custom, travelMode, routeStyle, sourceLanguage, place
        case shared, authorName, publishedAt, cloudRecordName
        case reversed
        case baseID = "baseId"
    }
}

/// The wrapper shape of `data/facts.json` and every exported region file.
struct FactsFile: Codable {
    var facts: [IslandFact]
}

struct IslandFact: Codable, Identifiable, Hashable {
    var id: String
    var category: String?
    var text: LocalizedText
}

struct RoutesManifest: Codable {
    var files: [String]
}
