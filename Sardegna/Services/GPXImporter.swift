import Foundation
import Combine
import MapKit
import CoreLocation

/// Import a GPX file and turn it into a full route with spoken highlights.
///
/// This is the bridge to every other route planner. Komoot has no public
/// API — they say so themselves, and the unofficial workarounds need your
/// password and break whenever Komoot changes something. But Komoot,
/// Strava, Wikiloc, RideWithGPS, Outdooractive and Garmin all export GPX,
/// so GPX is the format that actually works everywhere.
///
/// Finding the highlights is the interesting part. We walk along the track,
/// ask Wikipedia's geosearch endpoint what it knows near each sample point,
/// keep whatever sits close to the road, and turn the article summaries
/// into narration.
@MainActor
final class GPXImporter: ObservableObject {

    struct Progress {
        var message: String
        var fraction: Double?
    }

    @Published private(set) var progress: Progress?
    @Published private(set) var lastError: String?

    private let enrichment: EnrichmentService
    private var cancelled = false

    init(enrichment: EnrichmentService) {
        self.enrichment = enrichment
    }

    func cancel() { cancelled = true }

    // ── Parsing ───────────────────────────────────────────────────────

    struct ParsedTrack {
        var points: [GeoPoint]
        var name: String?
    }

    enum ImportError: LocalizedError {
        case notGPX
        case noPoints
        case tooFewPoints

        var errorDescription: String? {
            switch self {
            case .notGPX: return "Dit lijkt geen geldig GPX-bestand."
            case .noPoints: return "Geen track- of routepunten gevonden in dit bestand."
            case .tooFewPoints: return "Te weinig punten in dit bestand."
            }
        }
    }

    static func parse(_ data: Data) throws -> ParsedTrack {
        let parser = GPXParser()
        guard parser.parse(data) else { throw ImportError.notGPX }
        // Track points first; fall back to route points, then waypoints.
        let points = !parser.trackPoints.isEmpty ? parser.trackPoints
            : (!parser.routePoints.isEmpty ? parser.routePoints : parser.waypoints)
        guard !points.isEmpty else { throw ImportError.noPoints }
        guard points.count >= 2 else { throw ImportError.tooFewPoints }
        return ParsedTrack(points: points, name: parser.name)
    }

    // ── Building a route ──────────────────────────────────────────────

    func build(from data: Data,
               language: Language,
               fallbackName: String?,
               travelMode: TravelMode.ID,
               useIntelligence: IntelligenceService? = nil) async -> Route? {
        cancelled = false
        lastError = nil
        progress = Progress(message: Strings.text(.importParsing, language), fraction: nil)

        let mode = TravelMode.of(travelMode)

        let parsed: ParsedTrack
        do {
            parsed = try Self.parse(data)
        } catch {
            lastError = error.localizedDescription
            progress = nil
            return nil
        }

        let points = parsed.points
        let lengthMetres = Geo.length(of: points)
        let geometry = Geo.thinEvenly(points, to: 600)
        let waypoints = Geo.thinEvenly(points, to: 24)

        // Finding the places is the same job as in the route builder, so
        // it lives in one place rather than two that drift apart.
        let highlights = await HighlightFinder.find(
            along: geometry,
            mode: mode,
            language: language,
            enrichment: enrichment,
            useIntelligence: useIntelligence,
            onProgress: { [weak self] fraction, message in
                self?.progress = Progress(message: message, fraction: fraction)
            },
            isCancelled: { [weak self] in self?.cancelled ?? false }
        )
        if cancelled { progress = nil; return nil }

        // ── Assemble ──────────────────────────────────────────────────
        let km = Int((lengthMetres / 1000).rounded())
        let routeName = fallbackName?.isEmpty == false
            ? fallbackName!
            : (parsed.name ?? (language == .nl ? "Geïmporteerde route" : "Imported route"))

        let summaryText = language == .nl
            ? "Geïmporteerde \(mode.label.nl.lowercased())route van \(km) kilometer met \(highlights.count) plekken die de gids onderweg herkent."
            : "Imported \(mode.label.en.lowercased()) route of \(km) kilometres with \(highlights.count) places the guide recognises along the way."

        var route = Route(
            id: "custom-\(Int(Date().timeIntervalSince1970))",
            name: LocalizedText(both: routeName),
            region: LocalizedText(nl: "Eigen import", en: "Your import"),
            summary: LocalizedText(both: summaryText),
            distanceKm: km,
            durationMinutes: Int((Double(km) / mode.typicalSpeedKmh * 60).rounded()),
            character: LocalizedText(
                nl: "Uit GPX-bestand · \(mode.label.nl)",
                en: "From a GPX file · \(mode.label.en)"
            ),
            bestTime: LocalizedText(both: "—"),
            waypoints: waypoints,
            highlights: highlights,
            dining: [],
            geometry: geometry,
            custom: true,
            travelMode: mode.id,
            sourceLanguage: language
        )

        // Where is this? Looked up once and stored with the route, so the
        // home screen can group it and never has to ask again.
        progress = Progress(message: Strings.text(.importLocating, language), fraction: nil)
        if let midpoint = route.midpoint,
           let place = await HighlightFinder.lookupRegion(midpoint, language: language) {
            route.place = place
            if let region = place.region {
                route.region = LocalizedText(both: region)
            }
        }

        progress = nil
        return route
    }
}

/// A small XMLParser wrapper: GPX is simple enough that a full XML model is
/// more machinery than the job needs.
private final class GPXParser: NSObject, XMLParserDelegate {
    var trackPoints: [GeoPoint] = []
    var routePoints: [GeoPoint] = []
    var waypoints: [GeoPoint] = []
    var name: String?

    private var currentElement = ""
    private var elementStack: [String] = []
    private var textBuffer = ""
    private var sawGPXRoot = false

    func parse(_ data: Data) -> Bool {
        let parser = XMLParser(data: data)
        parser.delegate = self
        let ok = parser.parse()
        return ok && sawGPXRoot
    }

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        currentElement = elementName
        elementStack.append(elementName)
        textBuffer = ""

        if elementName == "gpx" { sawGPXRoot = true }

        guard let latText = attributeDict["lat"], let lonText = attributeDict["lon"],
              let lat = Double(latText), let lon = Double(lonText),
              lat.isFinite, lon.isFinite
        else { return }

        let point = GeoPoint(lat: lat, lon: lon)
        switch elementName {
        case "trkpt": trackPoints.append(point)
        case "rtept": routePoints.append(point)
        case "wpt": waypoints.append(point)
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        // The first <name> inside a track, route or the metadata block —
        // not the name of an individual waypoint.
        if elementName == "name", name == nil, elementStack.count >= 2 {
            let parent = elementStack[elementStack.count - 2]
            if ["trk", "rte", "metadata"].contains(parent) {
                let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { name = trimmed }
            }
        }
        if !elementStack.isEmpty { elementStack.removeLast() }
        textBuffer = ""
    }
}
