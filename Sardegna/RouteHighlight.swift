//
//  RouteHighlight.swift
//  Sardegna
//
//  Eén punt langs een route. De rol is losgekoppeld van het punt zelf: een
//  highlight is niet automatisch een waypoint. Dat is de kern van de fix.
//

import Foundation
import CoreLocation

// MARK: - Codeerbare coördinaat

public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public init(_ c: CLLocationCoordinate2D) {
        self.init(latitude: c.latitude, longitude: c.longitude)
    }

    public var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Rol

public enum HighlightRole: String, Codable, CaseIterable, Sendable {
    /// De route gaat er gegarandeerd doorheen.
    case waypoint
    /// Ligt binnen de corridor van de bestaande lijn: alleen vertellen.
    case driveBy
    /// Vraagt een omweg die binnen het budget past.
    case detour
    /// Bewust niet meegenomen, blijft zichtbaar zodat je hem terug kunt zetten.
    case skipped

    public func title(_ taal: String) -> String {
        switch (self, taal) {
        case (.waypoint, "nl"): return "Via dit punt"
        case (.driveBy, "nl"):  return "Onderweg vertellen"
        case (.detour, "nl"):   return "Omweg maken"
        case (.skipped, "nl"):  return "Overslaan"
        case (.waypoint, _):    return "Route through"
        case (.driveBy, _):     return "Tell in passing"
        case (.detour, _):      return "Take the detour"
        case (.skipped, _):     return "Skip"
        }
    }

    public var symbolName: String {
        switch self {
        case .waypoint: return "point.topleft.down.to.point.bottomright.curvepath"
        case .driveBy:  return "speaker.wave.2"
        case .detour:   return "arrow.triangle.branch"
        case .skipped:  return "minus.circle"
        }
    }
}

public enum HighlightOrigin: String, Codable, Sendable {
    /// Meegeleverd met een van de acht routes.
    case curated
    /// Gevonden via Overpass of Wikipedia.
    case discovered
    /// Zelf toegevoegd.
    case manual
    /// Uit een GPX-bestand (waypoint in het bestand).
    case gpx
}

// MARK: - Highlight

public struct RouteHighlight: Identifiable, Codable, Hashable, Sendable {

    public var id: UUID
    public var name: String
    public var subtitle: String?
    public var coordinate: Coordinate
    public var role: HighlightRole
    public var origin: HighlightOrigin
    /// Vastgezet door de gebruiker: nooit automatisch degraderen of weggooien.
    public var isPinned: Bool
    /// Verhaal in beide talen. Sluit aan op de bestaande scriptstructuur.
    public var storyNL: String?
    public var storyEN: String?
    public var wikipediaTitle: String?
    public var category: String?

    // Afgeleid — opnieuw berekend bij elke routeberekening, niet met de hand invullen.
    public var alongRoute: CLLocationDistance?
    public var offset: CLLocationDistance?
    public var side: Side?
    public var detourCost: TimeInterval?
    public var spur: RouteOverlap.Spur?
    /// Reden waarom een punt is overgeslagen, voor de banner en de lijst.
    public var placementNote: String?

    public init(id: UUID = UUID(),
                name: String,
                subtitle: String? = nil,
                coordinate: Coordinate,
                role: HighlightRole = .driveBy,
                origin: HighlightOrigin = .curated,
                isPinned: Bool = false,
                storyNL: String? = nil,
                storyEN: String? = nil,
                wikipediaTitle: String? = nil,
                category: String? = nil) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.coordinate = coordinate
        self.role = role
        self.origin = origin
        self.isPinned = isPinned
        self.storyNL = storyNL
        self.storyEN = storyEN
        self.wikipediaTitle = wikipediaTitle
        self.category = category
    }

    public var location: CLLocationCoordinate2D { coordinate.clLocation }

    /// Telt dit punt mee voor de routegeometrie?
    public var shapesRoute: Bool { role == .waypoint || role == .detour }

    /// Wordt dit punt onderweg uitgesproken?
    public var isSpoken: Bool { role != .skipped }

    public func story(_ taal: String) -> String? {
        taal == "nl" ? (storyNL ?? storyEN) : (storyEN ?? storyNL)
    }

    /// Korte statusregel voor de lijst: "aan de weg, rechts", "280 m links",
    /// "omweg 9 min", "heen en terug, 2 × 3,1 km".
    public func statusText(_ taal: String) -> String {
        if let spur { return spur.label(taal) }
        if role == .detour, let cost = detourCost {
            let minutes = Int((cost / 60).rounded())
            return taal == "nl" ? "omweg \(minutes) min" : "detour \(minutes) min"
        }
        guard let offset, let side else {
            return taal == "nl" ? "nog niet gemeten" : "not measured yet"
        }
        if offset < HighlightTuning.roadside {
            return taal == "nl" ? "aan de weg, \(side.spoken("nl"))"
                                : "roadside, \(side.spoken("en"))"
        }
        return "\(Int(offset.rounded())) m \(side.spoken(taal))"
    }
}

// MARK: - Kandidaat

/// Een nog niet aanvaard punt, zoals de vervangkandidaten in het bewerkscherm.
public struct HighlightCandidate: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var subtitle: String?
    public var coordinate: CLLocationCoordinate2D
    public var category: String?
    public var wikipediaTitle: String?
    public var origin: HighlightOrigin
    /// Afstand tot de lijn, gevuld door de classificatie.
    public var offset: CLLocationDistance?
    public var alongRoute: CLLocationDistance?
    public var side: Side?

    public init(id: String,
                name: String,
                subtitle: String? = nil,
                coordinate: CLLocationCoordinate2D,
                category: String? = nil,
                wikipediaTitle: String? = nil,
                origin: HighlightOrigin = .discovered) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.coordinate = coordinate
        self.category = category
        self.wikipediaTitle = wikipediaTitle
        self.origin = origin
    }

    public func asHighlight(role: HighlightRole = .driveBy) -> RouteHighlight {
        var h = RouteHighlight(name: name,
                               subtitle: subtitle,
                               coordinate: Coordinate(coordinate),
                               role: role,
                               origin: origin,
                               wikipediaTitle: wikipediaTitle,
                               category: category)
        h.alongRoute = alongRoute
        h.offset = offset
        h.side = side
        return h
    }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
