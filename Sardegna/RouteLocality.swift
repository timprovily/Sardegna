//
//  RouteLocality.swift
//  Sardegna
//
//  Land en streek van een route. Wordt één keer opgezocht en daarna bewaard,
//  zodat de bibliotheek ook zonder verbinding gegroepeerd blijft.
//

import Foundation
import CoreLocation

public struct RouteLocality: Codable, Hashable, Sendable {

    /// ISO 3166-1 alpha-2, hoofdletters. Sleutel voor groeperen en inklappen.
    public var countryCode: String
    /// Naam van het land in de taal van de app.
    public var country: String
    /// Streek of provincie, bijvoorbeeld "Sardegna" of "Zuid-Holland".
    public var region: String?
    /// Plaats bij het beginpunt, voor de tweede regel in de lijst.
    public var locality: String?

    public init(countryCode: String, country: String, region: String? = nil, locality: String? = nil) {
        self.countryCode = countryCode.uppercased()
        self.country = country
        self.region = region
        self.locality = locality
    }

    public static let unknown = RouteLocality(countryCode: "ZZ", country: "Onbekend")

    public var isUnknown: Bool { countryCode == "ZZ" }

    /// Vlagemoji uit de landcode. Twee regionale indicatoren.
    public var flag: String {
        guard countryCode.count == 2, !isUnknown else { return "🏳️" }
        let base: UInt32 = 127_397
        var s = ""
        for scalar in countryCode.unicodeScalars {
            if let v = UnicodeScalar(base + scalar.value) { s.unicodeScalars.append(v) }
        }
        return s
    }

    /// Landnaam in de gekozen taal, los van wat de geocoder teruggaf.
    public func localizedCountry(_ taal: String) -> String {
        guard !isUnknown else { return taal == "nl" ? "Onbekend" : "Unknown" }
        let locale = Locale(identifier: taal == "nl" ? "nl_NL" : "en_GB")
        return locale.localizedString(forRegionCode: countryCode) ?? country
    }

    public var regionKey: String { region ?? "—" }
}

// MARK: - Opzoeken

public actor LocalityResolver {

    public static let shared = LocalityResolver()

    private var cache: [String: RouteLocality] = [:]
    private let geocoder = CLGeocoder()
    private let fileURL: URL
    private var lastLookup: Date = .distantPast

    public init(filename: String = "locality-cache.json") {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil,
                                                 create: true)) ?? URL.temporaryDirectory
        let folder = base.appendingPathComponent("Sardegna", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.fileURL = folder.appendingPathComponent(filename)
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: RouteLocality].self, from: data) {
            cache = decoded
        }
    }

    /// Land en streek bij een coördinaat. Onthoudt het antwoord op drie
    /// decimalen, dus ongeveer honderd meter.
    public func locality(for coordinate: CLLocationCoordinate2D) async -> RouteLocality {
        let key = String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
        if let hit = cache[key] { return hit }

        // CLGeocoder is streng op aanroepfrequentie.
        let elapsed = Date().timeIntervalSince(lastLookup)
        if elapsed < 1.2 {
            try? await Task.sleep(nanoseconds: UInt64((1.2 - elapsed) * 1_000_000_000))
        }
        lastLookup = Date()

        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            if let p = placemarks.first, let code = p.isoCountryCode {
                let result = RouteLocality(countryCode: code,
                                           country: p.country ?? code,
                                           region: p.administrativeArea,
                                           locality: p.locality ?? p.subAdministrativeArea)
                cache[key] = result
                persist()
                return result
            }
        } catch {
            // Offline of afgeknepen: terugvallen op de ruwe indeling.
        }

        let fallback = CountryBounds.country(for: coordinate) ?? .unknown
        if !fallback.isUnknown {
            cache[key] = fallback
            persist()
        }
        return fallback
    }

    public func cached(for coordinate: CLLocationCoordinate2D) -> RouteLocality? {
        cache[String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)]
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Ruwe terugval

/// Grove omhullenden voor de landen waar de app in de praktijk mee te maken
/// heeft. Alleen bedoeld voor als de geocoder niets teruggeeft; de streek
/// blijft dan leeg.
enum CountryBounds {

    struct Box {
        let code: String
        let name: String
        let minLat, maxLat, minLon, maxLon: Double
    }

    static let boxes: [Box] = [
        .init(code: "IT", name: "Italië",       minLat: 35.4, maxLat: 47.1, minLon: 6.6,  maxLon: 18.6),
        .init(code: "NL", name: "Nederland",    minLat: 50.7, maxLat: 53.7, minLon: 3.3,  maxLon: 7.3),
        .init(code: "BE", name: "België",       minLat: 49.4, maxLat: 51.6, minLon: 2.5,  maxLon: 6.4),
        .init(code: "DE", name: "Duitsland",    minLat: 47.2, maxLat: 55.1, minLon: 5.8,  maxLon: 15.1),
        .init(code: "FR", name: "Frankrijk",    minLat: 41.3, maxLat: 51.1, minLon: -5.2, maxLon: 9.6),
        .init(code: "ES", name: "Spanje",       minLat: 35.9, maxLat: 43.8, minLon: -9.4, maxLon: 4.4),
        .init(code: "PT", name: "Portugal",     minLat: 36.9, maxLat: 42.2, minLon: -9.6, maxLon: -6.1),
        .init(code: "CH", name: "Zwitserland",  minLat: 45.8, maxLat: 47.9, minLon: 5.9,  maxLon: 10.6),
        .init(code: "AT", name: "Oostenrijk",   minLat: 46.3, maxLat: 49.1, minLon: 9.5,  maxLon: 17.2),
        .init(code: "GB", name: "Verenigd Koninkrijk", minLat: 49.8, maxLat: 60.9, minLon: -8.7, maxLon: 1.8),
        .init(code: "IE", name: "Ierland",      minLat: 51.4, maxLat: 55.5, minLon: -10.7, maxLon: -5.9),
        .init(code: "NO", name: "Noorwegen",    minLat: 57.9, maxLat: 71.2, minLon: 4.6,  maxLon: 31.1),
        .init(code: "SE", name: "Zweden",       minLat: 55.3, maxLat: 69.1, minLon: 11.0, maxLon: 24.2),
        .init(code: "DK", name: "Denemarken",   minLat: 54.5, maxLat: 57.8, minLon: 8.0,  maxLon: 15.2),
        .init(code: "GR", name: "Griekenland",  minLat: 34.8, maxLat: 41.8, minLon: 19.3, maxLon: 28.3),
        .init(code: "HR", name: "Kroatië",      minLat: 42.4, maxLat: 46.6, minLon: 13.5, maxLon: 19.4),
        .init(code: "SI", name: "Slovenië",     minLat: 45.4, maxLat: 46.9, minLon: 13.4, maxLon: 16.6)
    ]

    static func country(for c: CLLocationCoordinate2D) -> RouteLocality? {
        // Kleinste passende omhullende wint; anders vangt Frankrijk halve Europa.
        let matches = boxes.filter {
            c.latitude >= $0.minLat && c.latitude <= $0.maxLat &&
            c.longitude >= $0.minLon && c.longitude <= $0.maxLon
        }
        let smallest = matches.min {
            (($0.maxLat - $0.minLat) * ($0.maxLon - $0.minLon))
                < (($1.maxLat - $1.minLat) * ($1.maxLon - $1.minLon))
        }
        guard let smallest else { return nil }
        return RouteLocality(countryCode: smallest.code, country: smallest.name)
    }
}
