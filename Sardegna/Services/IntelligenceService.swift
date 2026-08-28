import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence, doing the one job it is actually good at here.
///
/// The on-device model is small. Ask it what happened at Tharros in 238 BC
/// and it will invent something plausible; hand it the Wikipedia article and
/// ask it to turn that into something worth listening to at eighty
/// kilometres an hour, and it is very good. So that is the only thing it is
/// asked to do: rewrite material we already have.
///
/// That also fixes the complaint this was built for. An imported route's
/// script *was* the Wikipedia summary — three sentences, cut off mid-thought
/// — and then the guide read the same summary out again as an afterword.
/// Now the summary becomes one written passage, and the afterword is
/// suppressed because it would repeat it.
///
/// Three things it has over the Anthropic path: it needs no API key, it
/// costs nothing, and it works with no signal — which matters on exactly the
/// roads this app is for. What it does not have is the range: a long,
/// atmospheric story is still better written by a large model.
@MainActor
final class IntelligenceService: ObservableObject {

    enum Availability: Equatable {
        case available
        /// The framework is there but the model is not usable right now:
        /// an ineligible device, Apple Intelligence switched off, or the
        /// model still downloading. Deliberately one case — the reasons
        /// live in the message, not in the type, so this leans on as
        /// little of a brand-new framework as possible.
        case notAvailable
        /// Below iOS 26, where the framework exists but the API does not.
        case tooOld
        /// Built with an SDK that predates the framework entirely.
        case notCompiled

        var canRun: Bool { self == .available }
    }

    struct Progress {
        var done: Int
        var total: Int
        var message: String
    }

    @Published private(set) var progress: Progress?
    @Published private(set) var lastResult: String?

    private var cancelled = false

    var isWorking: Bool { progress != nil }

    func cancel() { cancelled = true }

    // ── Is it there? ──────────────────────────────────────────────────

    var availability: Availability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return .available
            }
            return .notAvailable
        }
        return .tooOld
        #else
        return .notCompiled
        #endif
    }

    func explanation(_ language: Language) -> String {
        switch availability {
        case .available:
            return Strings.text(.intelligenceReady, language)
        case .notAvailable:
            return Strings.text(.intelligenceOff, language)
        case .tooOld:
            return Strings.text(.intelligenceUnsupported, language)
        case .notCompiled:
            return Strings.text(.intelligenceOldXcode, language)
        }
    }

    // ── Writing ───────────────────────────────────────────────────────

    /// Rewrites one place's source material into something spoken.
    /// Returns nil when the model is unavailable or declines.
    func story(for name: String, source: String, language: Language) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), availability.canRun else { return nil }

        let rules = language == .nl
            ? """
              Je bent een gesproken reisgids. Maak van het bronmateriaal hieronder \
              één vloeiend verhaal dat wordt voorgelezen aan iemand die er op dit \
              moment langsrijdt.

              Regels: uitsluitend lopende tekst, geen kopjes of opsommingen. Begin \
              midden in het verhaal, niet met "Welkom bij". Spreek de luisteraar aan \
              met "je". Gebruik alleen wat in het bronmateriaal staat — verzin geen \
              jaartallen, namen of gebeurtenissen. Honderdvijftig tot \
              tweehonderdvijftig woorden. Eindig af, niet met een vraag. Geef alleen \
              het verhaal terug.
              """
            : """
              You are a spoken road guide. Turn the source material below into one \
              flowing passage, read aloud to someone driving past it right now.

              Rules: continuous prose only, no headings or bullets. Start inside the \
              story, not with "Welcome to". Address the listener as "you". Use only \
              what is in the source material — invent no dates, names or events. \
              A hundred and fifty to two hundred and fifty words. Finish cleanly, not \
              with a question. Return only the passage.
              """

        let prompt = language == .nl
            ? "\(rules)\n\nPlek: \(name)\n\nBRONMATERIAAL:\n\(source)"
            : "\(rules)\n\nPlace: \(name)\n\nSOURCE MATERIAL:\n\(source)"

        do {
            let session = LanguageModelSession()
            let response = try await session.respond(to: prompt)
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            // A model that returns almost nothing has effectively declined;
            // the original extract is better than one stray sentence.
            return text.count > 80 ? text : nil
        } catch {
            // Guardrails, a cancelled session, or the model being evicted
            // under memory pressure. The caller keeps what it had.
            Log.warn("On-device model declined: \(error.localizedDescription)")
            return nil
        }
        #else
        return nil
        #endif
    }

    /// Rewrites every place on a route, in place, and reports as it goes.
    ///
    /// Sequential rather than parallel: the on-device model runs one session
    /// at a time anyway, and a queue of them would only compete for the same
    /// silicon while draining the battery faster.
    func rewrite(route: Route,
                 language: Language,
                 enrichment: EnrichmentService) async -> Route? {
        guard availability.canRun else { return nil }
        cancelled = false

        var updated = route
        // Places that already have a written passage are left alone, and so
        // are the hand-written ones on the bundled routes — those are better
        // than anything a 3-billion-parameter model will produce.
        let todo = route.highlights.indices.filter { index in
            let highlight = route.highlights[index]
            return highlight.scriptSource != .intelligence && highlight.wikipedia != nil
        }
        guard !todo.isEmpty else { return nil }

        progress = Progress(done: 0, total: todo.count, message: "")
        var written = 0

        for (step, index) in todo.enumerated() {
            if cancelled { break }
            let highlight = route.highlights[index]
            progress = Progress(
                done: step,
                total: todo.count,
                message: highlight.name[language]
            )

            // Prefer the full lead paragraph over the three sentences the
            // import kept — more to work from means a better passage.
            let source = await enrichment.fullExtract(
                title: highlight.wikipedia?[language] ?? highlight.name[language],
                language: language
            ) ?? highlight.script[language]

            guard let text = await story(
                for: highlight.name[language],
                source: source,
                language: language
            ) else { continue }

            updated.highlights[index].script = LocalizedText(both: text)
            updated.highlights[index].scriptSource = .intelligence
            written += 1
        }

        progress = nil
        lastResult = Strings.text(.intelligenceDone, language, ["n": String(written)])
        return written > 0 ? updated : nil
    }
}
