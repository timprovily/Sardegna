import Foundation
import Combine

/// Facts follow the region a route is in.
///
/// The forty that ship with the app are about Sardinia. On a cycle route
/// through Friesland they are worse than useless, so a route outside the
/// island gets its own set, fetched once at home and stored on the phone.
/// If nothing is known about a region the guide simply stays quiet about
/// it — better than a remark on Sardinian cheese while you ride past a
/// Frisian lake.
///
/// Two sources, in order of quality:
///   1. Your own Anthropic key, with the region's Wikipedia article handed
///      over as source material so there is less room for invention.
///   2. No key: the app builds them out of that same article. Less well
///      written, but it works without an account.
@MainActor
final class RegionFactsStore: ObservableObject {

    @Published private(set) var stored: [String: [IslandFact]] = [:]
    @Published private(set) var working: String?
    @Published private(set) var lastMessage: String?

    private let fileName = "region-facts.json"

    init() {
        stored = (try? JSONDecoder().decode(
            [String: [IslandFact]].self,
            from: Data(contentsOf: fileURL)
        )) ?? [:]
    }

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(fileName)
    }

    // ── Identifying a region ──────────────────────────────────────────

    /// Whether a route sits in the region the bundled facts are about.
    static func isSardinian(_ route: Route) -> Bool {
        if !(route.isCustom || route.isShared) { return true }
        let haystack = [
            route.place?.region, route.place?.country,
            route.region.nl, route.region.en
        ]
        .compactMap { $0?.lowercased() }
        .joined(separator: " ")
        return haystack.contains("sardegna") || haystack.contains("sardini")
    }

    static func regionName(for route: Route, language: Language) -> String {
        route.place?.region ?? route.region[language]
    }

    static func key(for route: Route, language: Language) -> String {
        let slug = regionName(for: route, language: language)
            .lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return "\(language.rawValue)--\(String(slug))"
    }

    /// What the guide should use on this route, right now, without going
    /// near the network.
    func facts(for route: Route, language: Language, bundled: [IslandFact]) -> [IslandFact] {
        if Self.isSardinian(route) { return bundled }
        return stored[Self.key(for: route, language: language)] ?? []
    }

    func count(for route: Route, language: Language) -> Int {
        stored[Self.key(for: route, language: language)]?.count ?? 0
    }

    // ── Fetching ──────────────────────────────────────────────────────

    func fetch(for route: Route, language: Language, model: String, enrichment: EnrichmentService) async {
        let region = Self.regionName(for: route, language: language)
        let key = Self.key(for: route, language: language)
        working = key
        lastMessage = nil
        defer { working = nil }

        let article = await enrichment.fullExtract(title: region, language: language)

        var facts: [IslandFact] = []
        if let apiKey = KeyStore.apiKey, apiKey.hasPrefix("sk-") {
            facts = await writeWithClaude(
                region: region, language: language, model: model,
                source: article, apiKey: apiKey
            )
        }
        if facts.isEmpty, let article {
            facts = Self.fromArticle(article, region: region, language: language)
        }

        guard !facts.isEmpty else {
            lastMessage = language == .nl
                ? "Niets gevonden over \(region)."
                : "Nothing found about \(region)."
            return
        }

        stored[key] = facts
        persist()
        lastMessage = Strings.text(.factsDone, language, [
            "n": String(facts.count), "region": region
        ])
    }

    func clear(for route: Route, language: Language) {
        stored.removeValue(forKey: Self.key(for: route, language: language))
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // ── The two sources ───────────────────────────────────────────────

    private func writeWithClaude(region: String,
                                 language: Language,
                                 model: String,
                                 source: String?,
                                 apiKey: String) async -> [IslandFact] {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = 120

        let system = language == .nl
            ? "Je schrijft korte gesproken weetjes voor een reisgids-app. Eén weetje per regel, geen nummering, geen opsommingstekens, geen markdown. Elk weetje is één of twee zinnen, wordt hardop voorgelezen, en gaat over de streek zelf: landschap, geschiedenis, eten, taal, gewoontes. Verzin geen jaartallen of namen die niet in het bronmateriaal staan; blijf anders algemener."
            : "You write short spoken facts for a travel guide app. One fact per line, no numbering, no bullets, no markdown. Each fact is one or two sentences, is read aloud, and is about the region itself: landscape, history, food, language, customs. Do not invent dates or names that are not in the source material; stay general instead."

        var prompt = language == .nl
            ? "Schrijf twintig weetjes over \(region)."
            : "Write twenty facts about \(region)."
        if let source {
            prompt += language == .nl ? "\n\nBRONMATERIAAL:\n" : "\n\nSOURCE MATERIAL:\n"
            prompt += source
        }

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 2000,
            "system": system,
            "messages": [["role": "user", "content": prompt]]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]]
        else { return [] }

        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")

        return text
            .split(separator: "\n")
            .map { line in
                line.trimmingCharacters(in: CharacterSet(charactersIn: " -•*0123456789.\t"))
            }
            .filter { $0.count > 40 }
            .enumerated()
            .map { index, line in
                IslandFact(
                    id: "ai-\(index)",
                    category: "region",
                    text: LocalizedText(both: line)
                )
            }
    }

    /// The keyless path: the region's own Wikipedia lead, cut into spoken
    /// sentences. Plainer than the written set, but it needs no account
    /// and it is at least about the right place.
    private static func fromArticle(_ article: String,
                                    region: String,
                                    language: Language) -> [IslandFact] {
        var sentences: [String] = []
        var buffer = ""
        for character in article {
            buffer.append(character)
            if character == "." || character == "!" || character == "?" {
                let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.count > 60 { sentences.append(trimmed) }
                buffer = ""
            }
        }

        // Pair sentences up: a single one out of context often reads as a
        // fragment, two together usually stands on its own.
        var facts: [IslandFact] = []
        var index = 0
        while index < sentences.count, facts.count < 20 {
            let pair = sentences[index..<min(index + 2, sentences.count)].joined(separator: " ")
            facts.append(
                IslandFact(
                    id: "wiki-\(facts.count)",
                    category: "region",
                    text: LocalizedText(both: pair)
                )
            )
            index += 2
        }
        return facts
    }
}
