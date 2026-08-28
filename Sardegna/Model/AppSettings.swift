import Foundation
import Combine
import SwiftUI

enum Language: String, Codable, CaseIterable, Identifiable {
    case nl
    case en

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .nl: return "Nederlands"
        case .en: return "English"
        }
    }

    /// The locale used for spoken output and for formatting numbers and
    /// times. Deliberately not the phone's locale: the app's language is a
    /// setting of its own, so a Dutch guide on an English phone still says
    /// "twaalf komma vier kilometer".
    var locale: Locale {
        switch self {
        case .nl: return Locale(identifier: "nl_NL")
        case .en: return Locale(identifier: "en_GB")
        }
    }

    var speechLanguageCode: String {
        switch self {
        case .nl: return "nl-NL"
        case .en: return "en-GB"
        }
    }

    var wikipediaHost: String { "\(rawValue).wikipedia.org" }

    static var systemDefault: Language {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "nl"
        return preferred.hasPrefix("en") ? .en : .nl
    }
}

enum ThemeSetting: String, Codable, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
}

/// Everything the user can change. Persisted to UserDefaults on every
/// write, which is cheap and means a crash mid-drive never loses a setting.
@MainActor
final class AppSettings: ObservableObject {

    private static let storageKey = "sardegna.settings.v1"

    @Published var language: Language { didSet { save() } }
    @Published var theme: ThemeSetting { didSet { save() } }

    // ── Voice ─────────────────────────────────────────────────────────
    /// Multiplier on the system's default rate, not an absolute value —
    /// see `SpeechService.utteranceRate` for how it lands on AVSpeech's
    /// odd 0…1 scale.
    @Published var speechRate: Double { didSet { save() } }
    @Published var chimeBeforeSpeech: Bool { didSet { save() } }
    /// Identifier of the chosen AVSpeechSynthesisVoice, or nil for
    /// "best available".
    @Published var voiceIdentifier: String? { didSet { save() } }

    // ── While travelling ──────────────────────────────────────────────
    @Published var turnByTurnEnabled: Bool { didSet { save() } }
    @Published var factsEnabled: Bool { didSet { save() } }
    /// Minutes of silence before an island fact. The travel mode caps this.
    @Published var factInterval: Int { didSet { save() } }
    @Published var onlineExtras: Bool { didSet { save() } }
    @Published var importMode: TravelMode.ID { didSet { save() } }

    // ── Audio ─────────────────────────────────────────────────────────
    /// Whether other apps' music is lowered while the guide talks. Off
    /// means the guide mixes at full volume over the top, which is worse,
    /// but some people prefer it to a duck that pumps.
    @Published var duckMusic: Bool { didSet { save() } }
    @Published var keepScreenAwake: Bool { didSet { save() } }

    // ── Map ───────────────────────────────────────────────────────────
    /// Whether the drive screen tilts into a perspective view. Off gives a
    /// flat, heading-up map, which some people find easier to read.
    @Published var map3D: Bool { didSet { save() } }

    // ── Sharing ───────────────────────────────────────────────────────
    /// The name attached to routes you publish. Empty means anonymous.
    @Published var publisherName: String { didSet { save() } }
    /// Whether the home screen pulls the shared library on launch.
    @Published var showSharedRoutes: Bool { didSet { save() } }
    /// People whose routes you never want to see again.
    ///
    /// Kept on the device rather than on the server: blocking is your
    /// judgement about what you want in your own library, not a verdict
    /// everyone else has to live with. It is also what Apple's rules on
    /// user-generated content require an app to offer.
    @Published var blockedPublishers: Set<String> { didSet { save() } }

    // ── Expanded stories ──────────────────────────────────────────────
    @Published var aiModel: String { didSet { save() } }

    init() {
        let stored = Self.readStored()
        language = stored.language.flatMap(Language.init(rawValue:)) ?? .systemDefault
        theme = stored.theme.flatMap(ThemeSetting.init(rawValue:)) ?? .auto
        speechRate = stored.speechRate ?? 0.95
        chimeBeforeSpeech = stored.chimeBeforeSpeech ?? true
        voiceIdentifier = stored.voiceIdentifier
        turnByTurnEnabled = stored.turnByTurnEnabled ?? true
        factsEnabled = stored.factsEnabled ?? true
        factInterval = stored.factInterval ?? 7
        onlineExtras = stored.onlineExtras ?? true
        importMode = stored.importMode ?? TravelMode.defaultID
        duckMusic = stored.duckMusic ?? true
        keepScreenAwake = stored.keepScreenAwake ?? true
        map3D = stored.map3D ?? true
        publisherName = stored.publisherName ?? ""
        showSharedRoutes = stored.showSharedRoutes ?? true
        blockedPublishers = Set(stored.blockedPublishers ?? [])
        aiModel = stored.aiModel ?? StoryWriter.defaultModel
        loaded = true
    }

    private var loaded = false

    func string(_ key: StringKey, _ vars: [String: String] = [:]) -> String {
        Strings.text(key, language, vars)
    }

    // ── Persistence ───────────────────────────────────────────────────

    private struct Stored: Codable {
        var language: String?
        var theme: String?
        var speechRate: Double?
        var chimeBeforeSpeech: Bool?
        var voiceIdentifier: String?
        var turnByTurnEnabled: Bool?
        var factsEnabled: Bool?
        var factInterval: Int?
        var onlineExtras: Bool?
        var importMode: String?
        var duckMusic: Bool?
        var keepScreenAwake: Bool?
        var map3D: Bool?
        var publisherName: String?
        var showSharedRoutes: Bool?
        var blockedPublishers: [String]?
        var aiModel: String?
    }

    private static func readStored() -> Stored {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(Stored.self, from: data)
        else { return Stored() }
        return decoded
    }

    private func save() {
        guard loaded else { return }
        let stored = Stored(
            language: language.rawValue,
            theme: theme.rawValue,
            speechRate: speechRate,
            chimeBeforeSpeech: chimeBeforeSpeech,
            voiceIdentifier: voiceIdentifier,
            turnByTurnEnabled: turnByTurnEnabled,
            factsEnabled: factsEnabled,
            factInterval: factInterval,
            onlineExtras: onlineExtras,
            importMode: importMode,
            duckMusic: duckMusic,
            keepScreenAwake: keepScreenAwake,
            map3D: map3D,
            publisherName: publisherName,
            showSharedRoutes: showSharedRoutes,
            blockedPublishers: Array(blockedPublishers),
            aiModel: aiModel
        )
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
