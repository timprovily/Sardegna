import Foundation
import Combine
import Security

/// The longer stories, written ahead of time and kept on the phone.
///
/// The design decision that matters is that generation runs *before* you
/// leave, on wifi. Writing live would fail in exactly the places this app
/// is for — the Supramonte, the SS125, the Barbagia — and would put a
/// network round trip between you and a story you are already driving past.
@MainActor
final class StoryStore: ObservableObject {

    @Published private(set) var stories: [String: String] = [:]

    private let fileName = "expanded-stories.json"

    init() {
        stories = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: fileURL))) ?? [:]
    }

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(fileName)
    }

    private func key(_ routeID: String, _ highlightID: String, _ language: Language) -> String {
        "\(routeID)|\(highlightID)|\(language.rawValue)"
    }

    func story(routeID: String, highlightID: String, language: Language) -> String? {
        stories[key(routeID, highlightID, language)]
    }

    func set(_ text: String, routeID: String, highlightID: String, language: Language) {
        stories[key(routeID, highlightID, language)] = text
        persist()
    }

    /// How many of a route's places already have a long story.
    func count(for route: Route, language: Language) -> Int {
        route.highlights.filter {
            story(routeID: route.storyKeyID, highlightID: $0.id, language: language) != nil
        }.count
    }

    func clear(route: Route, language: Language) {
        for highlight in route.highlights {
            stories.removeValue(forKey: key(route.storyKeyID, highlight.id, language))
        }
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(stories) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// Where the Anthropic key lives.
///
/// The web version had to keep it in `localStorage`, in a page anyone could
/// open. Here it goes in the keychain, which is what it should always have
/// been: encrypted at rest, tied to this device, and not included in an
/// unencrypted backup.
enum KeyStore {
    private static let service = "nl.sardegna.guide"
    private static let account = "anthropic-api-key"

    static var apiKey: String? {
        get {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data,
                  let text = String(data: data, encoding: .utf8),
                  !text.isEmpty
            else { return nil }
            return text
        }
        set {
            let base: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account
            ]
            SecItemDelete(base as CFDictionary)
            guard let newValue, !newValue.isEmpty,
                  let data = newValue.data(using: .utf8)
            else { return }
            var attributes = base
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(attributes as CFDictionary, nil)
        }
    }

    static var hasKey: Bool { (apiKey ?? "").hasPrefix("sk-") }
}

/// Writes a long story for every place on a route, one at a time.
///
/// Sequential on purpose: a burst of parallel requests is a good way to
/// meet a rate limit, and there is no hurry — you are doing this on the
/// sofa the night before.
@MainActor
final class StoryWriter: ObservableObject {

    static let defaultModel = "claude-sonnet-4-5"

    struct Model: Identifiable, Hashable {
        var id: String
        var label: String
    }

    static let models: [Model] = [
        Model(id: "claude-sonnet-4-5", label: "Sonnet — beste verhalen"),
        Model(id: "claude-haiku-4-5", label: "Haiku — sneller en goedkoper")
    ]

    struct Progress {
        var done = 0
        var total = 0
        var message = ""
    }

    @Published private(set) var progress: Progress?
    @Published private(set) var lastResult: String?

    private let enrichment: EnrichmentService
    private let store: StoryStore
    private var cancelled = false

    init(enrichment: EnrichmentService, store: StoryStore) {
        self.enrichment = enrichment
        self.store = store
    }

    var isWriting: Bool { progress != nil }

    func cancel() { cancelled = true }

    func write(route: Route, language: Language, model: String) async {
        guard let apiKey = KeyStore.apiKey, apiKey.hasPrefix("sk-") else { return }
        cancelled = false

        let todo = route.highlights.filter {
            store.story(routeID: route.storyKeyID, highlightID: $0.id, language: language) == nil
        }
        progress = Progress(done: 0, total: todo.count, message: "")
        var done = 0
        var failed = 0

        for highlight in todo {
            if cancelled { break }
            do {
                if let text = try await writeOne(
                    route: route, highlight: highlight,
                    language: language, model: model, apiKey: apiKey
                ) {
                    store.set(text, routeID: route.storyKeyID, highlightID: highlight.id, language: language)
                } else {
                    failed += 1
                }
            } catch let error as WriterError {
                // A single failure should not abandon the whole route — but
                // an auth problem will fail identically every time, so stop
                // there.
                if error.isFatal {
                    progress = nil
                    lastResult = error.message
                    return
                }
                failed += 1
            } catch {
                failed += 1
            }
            done += 1
            progress = Progress(done: done, total: todo.count, message: highlight.name[language])
            // Gentle spacing, well under any rate limit.
            try? await Task.sleep(for: .milliseconds(400))
        }

        progress = nil
        lastResult = Strings.text(.aiDoneMsg, language, [
            "done": String(done - failed),
            "failed": String(failed)
        ])
    }

    private func writeOne(route: Route,
                          highlight: Highlight,
                          language: Language,
                          model: String,
                          apiKey: String) async throws -> String? {
        // Give the model everything we know, so it elaborates rather than
        // invents.
        var wiki: String?
        if let title = highlight.wikipedia?[language] {
            wiki = await enrichment.fullExtract(title: title, language: language)
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = 120

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 1600,
            "system": Self.systemPrompt(language),
            "messages": [[
                "role": "user",
                "content": Self.userPrompt(route: route, highlight: highlight, language: language, wiki: wiki)
            ]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }

        switch http.statusCode {
        case 200:
            break
        case 401, 403:
            throw WriterError.auth(language)
        case 400:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw WriterError.badRequest(String(body.prefix(160)))
        case 429:
            // Back off once, then let the caller count it as a failure.
            try? await Task.sleep(for: .seconds(4))
            return nil
        default:
            return nil
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]]
        else { return nil }

        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return text.isEmpty ? nil : Self.cleanForSpeech(text)
    }

    enum WriterError: Error {
        case auth(Language)
        case badRequest(String)

        var isFatal: Bool { true }

        var message: String {
            switch self {
            case .auth(let language):
                return language == .nl
                    ? "De API-sleutel wordt geweigerd. Controleer hem in de Anthropic-console."
                    : "The API key was refused. Check it in the Anthropic console."
            case .badRequest(let detail):
                return detail
            }
        }
    }

    // ── Prompts ───────────────────────────────────────────────────────

    private static func systemPrompt(_ language: Language) -> String {
        if language == .nl {
            return [
                "Je bent een gesproken reisgids voor iemand die op dit moment door deze streek rijdt.",
                "",
                "Schrijf zoals een goede gids praat: vertellend, concreet, met oog voor het detail dat een plek anders maakt dan de vorige. Geen reisbrochure, geen opsomming van bezienswaardigheden, geen superlatieven.",
                "",
                "Harde eisen:",
                "- Uitsluitend lopende tekst. Geen kopjes, geen opsommingstekens, geen markdown, geen emoji. Alles wordt hardop voorgelezen.",
                "- Begin midden in het verhaal. Geen \"Welkom bij\" of \"We bevinden ons nu\".",
                "- Spreek de luisteraar aan met \"je\", en verwijs naar wat hij nu ziet: rechts, links, voor je, boven je.",
                "- Baseer je op het meegeleverde bronmateriaal. Verzin GEEN jaartallen, namen, afmetingen of gebeurtenissen die daar niet in staan. Weet je iets niet zeker, blijf dan algemener of laat het weg.",
                "- Getallen voluit in woorden waar dat natuurlijk klinkt, want dit wordt door een computerstem uitgesproken.",
                "- Lengte naar wat de plek verdient: een klein uitzichtpunt krijgt tweehonderdvijftig woorden, een stad met een verhaal mag naar zeshonderd. Rek niets op om lengte te halen.",
                "- Eindig af, niet met een vraag of een uitnodiging."
            ].joined(separator: "\n")
        }
        return [
            "You are a spoken road guide for someone driving through this region right now.",
            "",
            "Write the way a good guide talks: narrative, concrete, alert to the detail that makes this place different from the last one. Not a brochure, not a list of attractions, no superlatives.",
            "",
            "Hard requirements:",
            "- Continuous prose only. No headings, no bullet points, no markdown, no emoji. All of this is read aloud.",
            "- Start inside the story. No \"Welcome to\" or \"We are now at\".",
            "- Address the listener as \"you\", and point at what they can see now: on your right, ahead, above you.",
            "- Work from the source material provided. Do NOT invent dates, names, measurements or events that are not in it. If unsure, stay general or leave it out.",
            "- Length as the place deserves: a small viewpoint gets two hundred and fifty words, a town with a real story may run to six hundred. Never pad to reach a length.",
            "- Finish cleanly, not with a question or an invitation."
        ].joined(separator: "\n")
    }

    private static func userPrompt(route: Route,
                                   highlight: Highlight,
                                   language: Language,
                                   wiki: String?) -> String {
        var lines: [String] = []
        if language == .nl {
            lines.append("Route: \(route.name.nl) (\(route.region.nl))")
            lines.append("Plek: \(highlight.name.nl)")
            lines.append("Soort: \(highlight.kind)")
            lines.append("Coördinaten: \(highlight.lat), \(highlight.lon)")
            lines.append("")
            lines.append("BRONMATERIAAL — bestaande gidstekst:")
        } else {
            lines.append("Route: \(route.name.en) (\(route.region.en))")
            lines.append("Place: \(highlight.name.en)")
            lines.append("Type: \(highlight.kind)")
            lines.append("Coordinates: \(highlight.lat), \(highlight.lon)")
            lines.append("")
            lines.append("SOURCE MATERIAL — existing guide text:")
        }
        lines.append(highlight.script[language])

        if let wiki {
            lines.append("")
            lines.append(language == .nl ? "BRONMATERIAAL — Wikipedia:" : "SOURCE MATERIAL — Wikipedia:")
            lines.append(wiki)
        }

        lines.append("")
        lines.append(language == .nl
            ? "Schrijf hier een uitgebreider gesproken verhaal van. Behoud alles wat er feitelijk in staat, en werk het uit met context, achtergrond en sfeer die je zeker weet. Geef alleen de tekst terug."
            : "Expand this into a fuller spoken story. Keep every fact that is there, and develop it with context, background and atmosphere you are confident about. Return only the text.")
        return lines.joined(separator: "\n")
    }

    /// Strips anything that would be read out as punctuation soup.
    private static func cleanForSpeech(_ text: String) -> String {
        var result = text
        for pattern in ["(?m)^#{1,6}\\s+", "(?m)^[-*•]\\s+"] {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        result = result.replacingOccurrences(of: "\\*\\*(.*?)\\*\\*", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\*(.*?)\\*", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
