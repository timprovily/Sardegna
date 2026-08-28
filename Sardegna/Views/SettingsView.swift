import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var speech: SpeechService
    @EnvironmentObject private var publishers: PublisherDirectory
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var apiKeyDraft = ""
    @State private var keySaved = false

    var body: some View {
        Form {
            languageSection
            voiceSection
            travellingSection
            audioSection
            appearanceSection
            sharingSection
            storiesSection
        }
        .navigationTitle(model.string(.settingsTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(model.string(.close)) { dismiss() }
            }
        }
        .onAppear {
            apiKeyDraft = KeyStore.apiKey ?? ""
        }
    }

    // ── Sections ──────────────────────────────────────────────────────

    private var languageSection: some View {
        Section(model.string(.settingsLanguage)) {
            Picker(model.string(.settingsLanguage), selection: $settings.language) {
                ForEach(Language.allCases) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var voiceSection: some View {
        Section(model.string(.settingsVoice)) {
            NavigationLink {
                VoicePickerView()
            } label: {
                HStack {
                    Text(model.string(.settingsVoice))
                    Spacer()
                    Text(currentVoiceName)
                        .foregroundStyle(palette.ash)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading) {
                HStack {
                    Text(model.string(.settingsRate))
                    Spacer()
                    Text(String(format: "%.2f×", settings.speechRate))
                        .foregroundStyle(palette.ash)
                        .monospacedDigit()
                }
                Slider(value: $settings.speechRate, in: 0.6...1.4, step: 0.05)
            }

            Toggle(model.string(.settingsChime), isOn: $settings.chimeBeforeSpeech)

            Button {
                speech.speakNow(
                    SpokenItem(
                        title: model.string(.settingsSample),
                        body: model.string(.sampleText),
                        source: .system
                    )
                )
            } label: {
                Label(model.string(.settingsSample), systemImage: "speaker.wave.2.fill")
            }
        }
    }

    private var travellingSection: some View {
        Section(model.string(.settingsDriving)) {
            Toggle(model.string(.settingsTurnByTurn), isOn: $settings.turnByTurnEnabled)
            Toggle(model.string(.settingsFacts), isOn: $settings.factsEnabled)

            if settings.factsEnabled {
                Stepper(value: $settings.factInterval, in: 2...20) {
                    HStack {
                        Text(model.string(.settingsInterval))
                        Spacer()
                        Text("\(settings.factInterval) min").foregroundStyle(palette.ash)
                    }
                }
            }

            Toggle(model.string(.settingsWikipedia), isOn: $settings.onlineExtras)
        }
    }

    private var audioSection: some View {
        Section {
            Toggle(model.string(.settingsDuck), isOn: $settings.duckMusic)
            Toggle(model.string(.settingsAwake), isOn: $settings.keepScreenAwake)
        } header: {
            Text(model.string(.settingsAudio))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.string(.settingsDuckHint))
                Text(model.string(.settingsAwakeHint))
            }
        }
    }

    private var appearanceSection: some View {
        Section(model.string(.settingsAppearance)) {
            Picker(model.string(.settingsAppearance), selection: $settings.theme) {
                Text(model.string(.settingsThemeAuto)).tag(ThemeSetting.auto)
                Text(model.string(.settingsThemeLight)).tag(ThemeSetting.light)
                Text(model.string(.settingsThemeDark)).tag(ThemeSetting.dark)
            }
            .pickerStyle(.segmented)

            if settings.theme == .auto {
                Text(themeExplanation)
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            }
        }
    }

    private var sharingSection: some View {
        Section {
            TextField(model.string(.shareNameField), text: $settings.publisherName)
                .textInputAutocapitalization(.words)

            if let id = publishers.myRecordName {
                // Shown so it can be copied into
                // `Features.moderatorRecordName` — and so the person who
                // runs the library can quote it when someone reports a
                // route.
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.string(.adminYourID))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                    Text(id)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if publishers.isModerator {
                NavigationLink(model.string(.adminTitle)) { ModerationView() }
            }
        } header: {
            Text(model.string(.settingsSharing))
        } footer: {
            Text(model.string(.shareNameHint))
        }
        .task { await publishers.identify() }
    }

    private var storiesSection: some View {
        Section {
            SecureField(model.string(.aiKeyField), text: $apiKeyDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(saveKey)

            Button(keySaved ? model.string(.aiReady) : model.string(.shareSave)) {
                saveKey()
            }
            .disabled(apiKeyDraft.isEmpty)

            Picker(model.string(.settingsModel), selection: $settings.aiModel) {
                ForEach(StoryWriter.models) { option in
                    Text(option.label).tag(option.id)
                }
            }
        } header: {
            Text(model.string(.settingsStories))
        } footer: {
            Text(model.string(.aiExplain))
        }
    }

    // ── Helpers ───────────────────────────────────────────────────────

    private var currentVoiceName: String {
        guard let identifier = settings.voiceIdentifier,
              let match = speech.voices(for: settings.language).first(where: { $0.identifier == identifier })
        else { return model.string(.voiceAuto) }
        return match.name
    }

    private var themeExplanation: String {
        guard let position = model.location.position else {
            return settings.language == .nl
                ? "Volgt nu de instelling van je telefoon. Zodra de app je locatie heeft, schakelt hij op de echte zonsondergang."
                : "Currently following your phone's appearance setting. Once the app has your location, it switches on actual sunset."
        }
        switch SunTimes.compute(date: Date(), latitude: position.lat, longitude: position.lon) {
        case .alwaysUp, .alwaysDown:
            return settings.language == .nl
                ? "Poolnacht of middernachtzon op deze breedtegraad."
                : "Polar night or midnight sun at this latitude."
        case .times(let sunrise, let sunset):
            let formatter = DateFormatter()
            formatter.locale = settings.language.locale
            formatter.dateFormat = "HH:mm"
            return settings.language == .nl
                ? "Licht vanaf \(formatter.string(from: sunrise)), donker vanaf \(formatter.string(from: sunset))."
                : "Light from \(formatter.string(from: sunrise)), dark from \(formatter.string(from: sunset))."
        }
    }

    private func saveKey() {
        KeyStore.apiKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        keySaved = KeyStore.hasKey
    }
}

/// Every voice installed for the current language.
///
/// The list the web version could show was Apple's compact voices and
/// nothing else — Safari never exposes the Enhanced and Premium voices you
/// download in iOS Settings. A native app gets all of them, and gets the
/// quality and the gender as real fields rather than guesses from the name.
struct VoicePickerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var speech: SpeechService
    @Environment(\.palette) private var palette

    var body: some View {
        let voices = speech.voices(for: settings.language)

        return List {
            Section {
                Button {
                    settings.voiceIdentifier = nil
                } label: {
                    HStack {
                        Text(model.string(.voiceAuto))
                            .foregroundStyle(palette.quartz)
                        Spacer()
                        if settings.voiceIdentifier == nil {
                            Image(systemName: "checkmark").foregroundStyle(palette.sea)
                        }
                    }
                }
            }

            Section {
                if voices.isEmpty {
                    Text(model.string(.voiceNone)).foregroundStyle(palette.ash)
                }
                ForEach(voices) { voice in
                    HStack(spacing: 10) {
                        Button {
                            settings.voiceIdentifier = voice.identifier
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(voice.name)
                                    .foregroundStyle(palette.quartz)
                                Text(subtitle(for: voice))
                                    .font(.caption)
                                    .foregroundStyle(palette.ash)
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 0)

                        if settings.voiceIdentifier == voice.identifier {
                            Image(systemName: "checkmark").foregroundStyle(palette.sea)
                        }

                        Button {
                            speech.preview(
                                voiceIdentifier: voice.identifier,
                                text: model.string(.sampleText)
                            )
                        } label: {
                            Image(systemName: "play.circle")
                                .font(.system(size: 22))
                                .foregroundStyle(palette.sea)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.string(.voicePlay))
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if voices.allSatisfy({ $0.qualityRank <= 1 }) && !voices.isEmpty {
                        Text(model.string(.voiceOnlyBasic))
                    }
                    Text(model.string(.voiceHint))
                }
            }
        }
        .navigationTitle(model.string(.settingsVoice))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func subtitle(for voice: VoiceOption) -> String {
        var parts = [voice.qualityLabel(settings.language)]
        if let gender = voice.genderLabel(settings.language) { parts.append(gender) }
        parts.append(voice.languageCode)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
