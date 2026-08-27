import Foundation
import AVFoundation
import Combine

/// What a spoken item is *about*, which decides what skipping it means.
enum SpeechSource: Equatable {
    case system
    case navigation
    case highlight(String)
    case fact(String)
    /// The Wikipedia paragraph that follows a story. Deliberately its own
    /// case: it plays *after* you have already been told about the place,
    /// so silencing it must not be read as "skip this stop".
    case enrichment(String)

    var isHighlight: Bool {
        if case .highlight = self { return true }
        return false
    }

    var highlightID: String? {
        if case .highlight(let id) = self { return id }
        return nil
    }
}

struct SpokenItem: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var body: String
    var source: SpeechSource
}

/// Reads the guide out loud.
///
/// Where the web version fought `speechSynthesis` — an engine that lies
/// about whether it is speaking, drops `onend`, silently truncates long
/// text and hides every good voice — `AVSpeechSynthesizer` simply works.
/// Two things follow from that. Long stories go out as a single utterance
/// rather than being cut into two-hundred-character chunks, so the prosody
/// runs across sentence boundaries the way it should. And the Enhanced and
/// Premium voices the user downloaded in iOS Settings are available here,
/// which was the single most-felt limitation of the web build.
@MainActor
final class SpeechService: NSObject, ObservableObject {

    @Published private(set) var current: SpokenItem?
    @Published private(set) var isSpeaking = false
    /// The word currently being spoken, so the drive screen can follow
    /// along. Nil outside an utterance.
    @Published private(set) var spokenPrefix: String = ""

    var language: Language = .nl
    /// Multiplier on the system's default rate, as in the web app.
    var rateMultiplier: Double = 0.95
    var playChime = true
    /// The voice the user picked, or nil for "best available".
    var preferredVoiceIdentifier: String?

    /// Fires when an item starts, and when one finishes — whether it ran
    /// to the end or was cut off. The tour engine uses the first to know
    /// which place is being talked about, and the second to time the gaps
    /// between facts.
    let itemStarted = PassthroughSubject<SpokenItem, Never>()
    let itemFinished = PassthroughSubject<Void, Never>()

    private let synthesizer = AVSpeechSynthesizer()
    private var queue: [SpokenItem] = []
    private var history: [SpokenItem] = []
    private var chimePlayer: AVAudioPlayer?
    /// Bumped on every forced stop. A delegate callback that arrives from
    /// an utterance we already cancelled carries an old token and is
    /// ignored, so it can never advance the queue of whatever we spoke
    /// next.
    private var token = 0

    override init() {
        super.init()
        synthesizer.delegate = self
        prepareChime()
    }

    // ── Queueing ──────────────────────────────────────────────────────

    /// Adds an item to the back of the queue. Never interrupts.
    func enqueue(_ item: SpokenItem) {
        queue.append(item)
        pump()
    }

    /// Speaks immediately, dropping whatever is mid-sentence and clearing
    /// the queue. Used for turn prompts and for explicit taps — safety and
    /// a deliberate button press both outrank a story in progress.
    func speakNow(_ item: SpokenItem) {
        token += 1
        queue.removeAll()
        hardStop()
        queue.append(item)
        pump()
    }

    /// Silences what is playing and moves on to whatever is queued behind
    /// it. The tour engine decides separately whether this also means
    /// "and I don't want to see that place".
    func skip() {
        token += 1
        let had = current
        current = nil
        isSpeaking = false
        spokenPrefix = ""
        hardStop()
        if had != nil { itemFinished.send() }
        pump()
    }

    func stopAll() {
        token += 1
        queue.removeAll()
        hardStop()
        current = nil
        isSpeaking = false
        spokenPrefix = ""
        AudioSession.shared.deactivate()
    }

    func repeatLast() {
        guard let last = history.last else { return }
        speakNow(SpokenItem(title: last.title, body: last.body, source: last.source))
    }

    private func hardStop() {
        chimePlayer?.stop()
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func pump() {
        guard !isSpeaking, !queue.isEmpty else {
            if queue.isEmpty && !isSpeaking {
                // Let the music come back up. Only when there is genuinely
                // nothing left — deactivating between two queued stories
                // would make the volume pump.
                AudioSession.shared.deactivate()
            }
            return
        }

        let item = queue.removeFirst()
        current = item
        isSpeaking = true
        spokenPrefix = ""
        history.append(item)
        if history.count > 60 { history.removeFirst() }
        itemStarted.send(item)

        AudioSession.shared.activate()

        let generation = token
        if playChime, item.source != .navigation {
            // No chime in front of a turn instruction: those are already
            // urgent and a two-note flourish only delays them.
            playChimeSound()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self, generation == self.token else { return }
                self.speak(item)
            }
        } else {
            speak(item)
        }
    }

    private func speak(_ item: SpokenItem) {
        let utterance = AVSpeechUtterance(string: item.body)
        utterance.voice = resolvedVoice()
        utterance.rate = utteranceRate
        // A shade of extra breathing room at the start, so the first word
        // is not clipped by a Bluetooth link that is still waking up.
        utterance.preUtteranceDelay = 0.15
        utterance.postUtteranceDelay = 0.1
        synthesizer.speak(utterance)
    }

    /// AVSpeech's rate scale is not linear and not centred on 1.0: normal
    /// speech sits at `AVSpeechUtteranceDefaultSpeechRate` (0.5), and the
    /// usable range is roughly half to double that. The setting is a
    /// multiplier, so it is applied around the default and clamped.
    private var utteranceRate: Float {
        let base = Double(AVSpeechUtteranceDefaultSpeechRate)
        let scaled = base * rateMultiplier
        return Float(min(Double(AVSpeechUtteranceMaximumSpeechRate),
                         max(Double(AVSpeechUtteranceMinimumSpeechRate), scaled)))
    }

    // ── Voices ────────────────────────────────────────────────────────

    /// Every voice installed for a language, best first.
    ///
    /// Unlike the Web Speech API, AVFoundation reports quality and gender
    /// as real fields, so none of the web version's name-guessing survives
    /// here. What remains is the preference for the exact region — nl-NL
    /// over nl-BE, en-GB over en-AU — which is a matter of taste rather
    /// than quality and stays a tiebreak.
    func voices(for language: Language) -> [VoiceOption] {
        let prefix = language.rawValue
        let preferredRegion = language.speechLanguageCode

        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix(prefix) }
            .map { voice in
                VoiceOption(
                    identifier: voice.identifier,
                    name: voice.name,
                    languageCode: voice.language,
                    quality: voice.quality,
                    gender: voice.gender,
                    exactRegion: voice.language.caseInsensitiveCompare(preferredRegion) == .orderedSame
                )
            }
            .sorted { a, b in
                if a.qualityRank != b.qualityRank { return a.qualityRank > b.qualityRank }
                if a.exactRegion != b.exactRegion { return a.exactRegion }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    /// The voice to speak with: the chosen one if it is still installed,
    /// otherwise the best available. A voice deleted from the phone, or a
    /// switch to a language it does not cover, falls through here rather
    /// than leaving the guide mute.
    func resolvedVoice() -> AVSpeechSynthesisVoice? {
        if let preferredVoiceIdentifier,
           let exact = AVSpeechSynthesisVoice(identifier: preferredVoiceIdentifier),
           exact.language.lowercased().hasPrefix(language.rawValue) {
            return exact
        }
        if let best = voices(for: language).first {
            return AVSpeechSynthesisVoice(identifier: best.identifier)
        }
        return AVSpeechSynthesisVoice(language: language.speechLanguageCode)
    }

    /// Plays one voice without changing the selection, for the picker.
    func preview(voiceIdentifier: String, text: String) {
        token += 1
        queue.removeAll()
        hardStop()
        AudioSession.shared.activate()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier)
        utterance.rate = utteranceRate
        current = nil
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    // ── Chime ─────────────────────────────────────────────────────────

    private func prepareChime() {
        guard let url = Bundle.main.url(forResource: "chime", withExtension: "wav") else { return }
        chimePlayer = try? AVAudioPlayer(contentsOf: url)
        chimePlayer?.volume = 0.5
        chimePlayer?.prepareToPlay()
    }

    private func playChimeSound() {
        chimePlayer?.currentTime = 0
        chimePlayer?.play()
    }
}

extension SpeechService: AVSpeechSynthesizerDelegate {

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       willSpeakRangeOfSpeechString characterRange: NSRange,
                                       utterance: AVSpeechUtterance) {
        Task { @MainActor in
            let text = utterance.speechString as NSString
            let end = min(characterRange.location + characterRange.length, text.length)
            self.spokenPrefix = text.substring(to: end)
        }
    }

    private func finish() {
        guard isSpeaking else { return }
        isSpeaking = false
        current = nil
        spokenPrefix = ""
        itemFinished.send()
        pump()
    }
}

struct VoiceOption: Identifiable, Hashable {
    var id: String { identifier }
    let identifier: String
    let name: String
    let languageCode: String
    let quality: AVSpeechSynthesisVoiceQuality
    let gender: AVSpeechSynthesisVoiceGender
    let exactRegion: Bool

    // A voice *is* its identifier — two entries with the same one are the
    // same voice however they were built. Spelling this out also keeps the
    // conformance off AVFoundation's imported enums.
    static func == (lhs: VoiceOption, rhs: VoiceOption) -> Bool {
        lhs.identifier == rhs.identifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(identifier)
    }

    var qualityRank: Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    func qualityLabel(_ language: Language) -> String {
        switch quality {
        case .premium: return Strings.text(.voicePremium, language)
        case .enhanced: return Strings.text(.voiceEnhanced, language)
        default: return Strings.text(.voiceCompact, language)
        }
    }

    func genderLabel(_ language: Language) -> String? {
        switch gender {
        case .female: return Strings.text(.voiceFemale, language)
        case .male: return Strings.text(.voiceMale, language)
        default: return nil
        }
    }
}
