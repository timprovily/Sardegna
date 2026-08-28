import Foundation
import CoreLocation
import MapKit

/// Finds the places worth talking about along a line.
///
/// Shared by the GPX import and the route builder, because the job is
/// identical once you have a line: walk along it, ask Wikipedia what it
/// knows nearby, keep what sits close to the road, spread the survivors out
/// so you do not get six articles about the same village in a row, and turn
/// each one into something to say.
enum HighlightFinder {

    struct Profile {
        var spacing: Double
        var radius: Int
        var maxFromRoute: Double
        var minSpacing: Double
        var max: Int
    }

    /// Search density scales with the mode. Striding four kilometres along a
    /// twelve-kilometre walking route would sample it three times and miss
    /// almost everything worth saying.
    ///
    /// `maxFromRoute` used to be two and a half kilometres in the car,
    /// which is where the "it told me about something I never saw"
    /// complaint came from: at that distance a place is behind a ridge,
    /// and the guide is describing scenery that is not there. Six hundred
    /// metres is roughly what you can pick out from a moving car on an
    /// open road.
    ///
    /// Places further out are not lost — they are simply not added
    /// automatically. The points screen will find them when you go looking,
    /// weigh what the detour costs, and let you decide.
    static func profile(for mode: TravelMode) -> Profile {
        switch mode.id {
        case "bike":
            return Profile(spacing: 1500, radius: 3000, maxFromRoute: 400, minSpacing: 500, max: 20)
        case "walk":
            return Profile(spacing: 600, radius: 1200, maxFromRoute: 250, minSpacing: 200, max: 24)
        default:
            return Profile(spacing: 4000, radius: 6000, maxFromRoute: 600, minSpacing: 1500, max: 14)
        }
    }

    /// - Parameter useIntelligence: when the on-device model is available,
    ///   each place's Wikipedia material is rewritten into a proper spoken
    ///   passage instead of a truncated extract. Either way the result is
    ///   marked as coming from Wikipedia, so the guide knows not to read
    ///   the same paragraph out again afterwards.
    static func find(along line: [GeoPoint],
                     mode: TravelMode,
                     language: Language,
                     enrichment: EnrichmentService,
                     useIntelligence: IntelligenceService?,
                     onProgress: @MainActor @escaping (Double, String) -> Void,
                     isCancelled: @MainActor @escaping () -> Bool) async -> [Highlight] {
        let profile = profile(for: mode)
        let samples = Geo.sample(line, spacingMetres: profile.spacing)
        var candidates: [Int: Candidate] = [:]

        for (index, sample) in samples.enumerated() {
            if await isCancelled() { return [] }
            await onProgress(
                Double(index) / Double(max(1, samples.count)) * 0.5,
                Strings.text(.importSearching, language)
            )
            for hit in await geosearch(sample, language: language, radius: profile.radius)
            where candidates[hit.pageid] == nil {
                let point = GeoPoint(lat: hit.lat, lon: hit.lon)
                let offRoute = Geo.distanceToPolyline(point, line)
                guard offRoute <= profile.maxFromRoute else { continue }
                candidates[hit.pageid] = Candidate(
                    pageID: hit.pageid, title: hit.title, point: point, offRoute: offRoute
                )
            }
            // Be a good citizen towards a free public API.
            try? await Task.sleep(for: .milliseconds(120))
        }

        // Prefer things close to the road, then spread them along the line.
        var chosen: [Candidate] = []
        for candidate in candidates.values.sorted(by: { $0.offRoute < $1.offRoute }) {
            if chosen.count >= profile.max { break }
            let tooClose = chosen.contains {
                Geo.distance($0.point, candidate.point) < profile.minSpacing
            }
            if !tooClose { chosen.append(candidate) }
        }

        // Back into the order you will actually travel past them.
        let indexAlong: (GeoPoint) -> Int = { Geo.nearestIndex($0, line).index }
        chosen.sort { indexAlong($0.point) < indexAlong($1.point) }

        let rewriting = await useIntelligence?.availability.canRun ?? false

        var highlights: [Highlight] = []
        for (index, candidate) in chosen.enumerated() {
            if await isCancelled() { return highlights }
            await onProgress(
                0.5 + Double(index) / Double(max(1, chosen.count)) * 0.5,
                Strings.text(rewriting ? .buildWriting : .importSummaries, language)
            )

            guard let extract = await enrichment.fullExtract(
                title: candidate.title, language: language
            ) else { continue }

            var script = shorten(extract)
            var source = ScriptSource.wikipedia

            if rewriting, let model = useIntelligence,
               let written = await model.story(
                    for: candidate.title, source: extract, language: language
               ) {
                script = written
                source = .intelligence
            }

            highlights.append(
                Highlight(
                    id: "wiki-\(candidate.pageID)",
                    kind: guessKind(candidate.title),
                    lat: candidate.point.lat,
                    lon: candidate.point.lon,
                    radius: mode.highlightRadius,
                    // Built in one language. Rather than machine-translating
                    // — and getting it subtly wrong — both slots hold the
                    // same text and the UI says so.
                    name: LocalizedText(both: candidate.title),
                    wikipedia: LocalizedText(both: candidate.title),
                    script: LocalizedText(both: script),
                    scriptSource: source
                )
            )
        }
        return highlights
    }

    // ── Wikipedia ─────────────────────────────────────────────────────

    struct Candidate {
        var pageID: Int
        var title: String
        var point: GeoPoint
        var offRoute: Double
    }

    struct GeoSearchResponse: Decodable {
        struct Query: Decodable { var geosearch: [Hit] }
        struct Hit: Decodable {
            var pageid: Int
            var title: String
            var lat: Double
            var lon: Double
        }
        var query: Query?
    }

    static func geosearch(_ point: GeoPoint,
                          language: Language,
                          radius: Int) async -> [GeoSearchResponse.Hit] {
        var components = URLComponents(string: "https://\(language.wikipediaHost)/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "geosearch"),
            URLQueryItem(name: "gscoord", value: "\(point.lat)|\(point.lon)"),
            URLQueryItem(name: "gsradius", value: String(radius)),
            URLQueryItem(name: "gslimit", value: "20"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Sardegna/1.0 (spoken road guide; personal use)",
                         forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let decoded = try? JSONDecoder().decode(GeoSearchResponse.self, from: data)
        else { return [] }
        return decoded.query?.geosearch ?? []
    }

    /// Reverse-geocodes the middle of a route into a country and a region.
    ///
    /// `CLGeocoder` is on the phone already, needs no key, obeys no third
    /// party's rate limit and returns names in the app's language.
    static func lookupRegion(_ point: GeoPoint, language: Language) async -> Place? {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: point.lat, longitude: point.lon)
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(
            location, preferredLocale: language.locale
        ), let placemark = placemarks.first else { return nil }

        // Granularity varies by country: an Italian province, a Dutch
        // province and a French department land in different fields, so
        // take the first that is actually filled.
        let region = placemark.administrativeArea
            ?? placemark.subAdministrativeArea
            ?? placemark.locality
        return Place(
            country: placemark.country,
            countryCode: placemark.isoCountryCode,
            region: region
        )
    }

    // ── Text ──────────────────────────────────────────────────────────

    /// Trims an extract to something that reads well at 80 km/h.
    static func shorten(_ text: String, maxSentences: Int = 3) -> String {
        var sentences: [String] = []
        var buffer = ""
        for character in text {
            buffer.append(character)
            if character == "." || character == "!" || character == "?" {
                sentences.append(buffer.trimmingCharacters(in: .whitespaces))
                buffer = ""
                if sentences.count >= maxSentences { break }
            }
        }
        var out = sentences.isEmpty ? text : sentences.joined(separator: " ")
        if out.count > 600 {
            out = String(out.prefix(600))
            if let lastSpace = out.lastIndex(of: " ") { out = String(out[out.startIndex..<lastSpace]) }
            out += "…"
        }
        return out
    }

    /// Guesses a category from the article title, purely for the map icon.
    static func guessKind(_ title: String) -> String {
        let lowered = title.lowercased()
        func matches(_ patterns: [String]) -> Bool { patterns.contains { lowered.contains($0) } }
        if matches(["nuraghe", "nuraxi", "tomba", "necropoli", "domus", "tharros", "archeolog"]) { return "archaeology" }
        if matches(["spiaggia", "cala", "beach", "strand", "playa"]) { return "beach" }
        if matches(["monte", "punta", "cima", "gola", "grotta", "parco", "lago", "isola", "capo"]) { return "nature" }
        if matches(["chiesa", "basilica", "castello", "torre", "museo", "santuario", "palazzo"]) { return "heritage" }
        if matches(["miniera", "minier"]) { return "mining" }
        if matches(["passo", "valico"]) { return "pass" }
        return "town"
    }
}
