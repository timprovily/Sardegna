//
//  Adapters.swift
//  Sardegna
//
//  Dit bestand koppelt de nieuwe laag aan de typen die er al zijn. Het is het
//  enige bestand dat je hoeft aan te passen aan je eigen namen; de rest sluit
//  hierop aan.
//
//  Alles staat in `#if false` zodat het project blijft bouwen voordat je het
//  invult. Zet het blok aan zodra de namen kloppen.
//

import Foundation
import CoreLocation
import MapKit

#if false

// MARK: - Eigen routes

// Vervang `ScenicRoute` door het type van de acht meegeleverde routes.
extension ScenicRoute: GroupableRoute {
    public var groupingID: String { id.uuidString }        // of `slug`, als je die hebt
    public var displayTitle: String { title }
    public var displaySubtitle: String? { summary }
    public var startCoordinate: CLLocationCoordinate2D { coordinates.first ?? .init() }
    public var locality: RouteLocality? { nil }            // wordt opgezocht door LocalityIndex
    public var routeDistance: CLLocationDistance { distance }
}

// MARK: - Gedeelde routes

// Voeg aan het CloudKit-recordtype `SharedRoute` twee velden toe: `countryCode`
// (String) en `region` (String). De deler weet het land al, dus dan hoeft de
// ontvanger niets te geocoderen — en werkt het groeperen ook offline.
extension SharedRoute: GroupableRoute {
    public var groupingID: String { recordName }
    public var displayTitle: String { name }
    public var displaySubtitle: String? { publisherName }
    public var startCoordinate: CLLocationCoordinate2D { startPoint }
    public var locality: RouteLocality? {
        guard let countryCode, !countryCode.isEmpty else { return nil }
        return RouteLocality(countryCode: countryCode,
                             country: countryCode,
                             region: region)
    }
    public var routeDistance: CLLocationDistance { distance }
}

// MARK: - Van bestaande highlights naar het nieuwe model

extension Highlight {       // jouw huidige type
    func asRouteHighlight() -> RouteHighlight {
        var h = RouteHighlight(id: id,
                               name: title,
                               subtitle: category,
                               coordinate: Coordinate(coordinate),
                               role: .driveBy,          // rol komt uit de classificatie
                               origin: .curated,
                               storyNL: scriptNL,
                               storyEN: scriptEN)
        h.wikipediaTitle = wikipediaTitle
        return h
    }
}

// MARK: - Een planner voor een bestaande route

extension ScenicRoute {
    @MainActor
    func makePlanner() -> RoutePlanner {
        RoutePlanner(routeID: groupingID,
                     mode: isImportedGPX ? .fixedLine : .routable,
                     transport: .automobile,
                     taal: AppLanguage.current,
                     start: Coordinate(coordinates.first ?? .init()),
                     end: Coordinate(coordinates.last ?? .init()),
                     baseLine: coordinates,
                     highlights: highlights.map { $0.asRouteHighlight() })
    }
}

#endif

// MARK: - Voorbeeldtype om mee te testen

/// Minimale route waarmee je de nieuwe schermen kunt draaien voordat je de
/// echte typen hebt aangesloten.
public struct DemoRoute: GroupableRoute {
    public let id = UUID()
    public var groupingID: String { id.uuidString }
    public var displayTitle: String
    public var displaySubtitle: String?
    public var startCoordinate: CLLocationCoordinate2D
    public var locality: RouteLocality?
    public var routeDistance: CLLocationDistance

    public init(title: String,
                subtitle: String? = nil,
                start: CLLocationCoordinate2D,
                locality: RouteLocality? = nil,
                distance: CLLocationDistance = 0) {
        self.displayTitle = title
        self.displaySubtitle = subtitle
        self.startCoordinate = start
        self.locality = locality
        self.routeDistance = distance
    }
}
