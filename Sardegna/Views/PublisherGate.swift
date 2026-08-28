import SwiftUI

/// The door in front of the shared library and the publish button.
///
/// It asks for two things: an iCloud account, which the phone already has
/// and which is what makes a ban stick, and a name to put on your routes,
/// which is what makes the library readable to everybody else.
///
/// It deliberately does not ask for an email address or a password. The
/// account underneath is the same Apple ID either way, so a second set of
/// credentials would give the moderator nothing extra to ban — only the app
/// something extra to lose.
struct PublisherGate<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var directory: PublisherDirectory
    @Environment(\.palette) private var palette

    /// Where the door is standing, which is only a matter of chrome: on its
    /// own screen it gets a panel and margins, inside one it must not, or
    /// you end up with a card inside a card.
    enum Placement { case screen, inline }

    /// Shown above the name field, so the reason for the door depends on
    /// which door it is.
    let purpose: StringKey
    var placement: Placement = .screen
    @ViewBuilder var content: () -> Content

    @State private var typedName: String = ""
    @State private var working = false

    var body: some View {
        Group {
            if !Features.cloudSharing {
                // No iCloud entitlement in this build, so there is no
                // library to be let into. Say that rather than asking for a
                // name that would go nowhere.
                notice(model.string(.shareUnavailable), symbol: "lock.icloud")
            } else {
                gateBody
            }
        }
    }

    @ViewBuilder
    private var gateBody: some View {
        Group {
            switch directory.membership {
            case .member:
                content()
            case .unknown:
                ProgressView(model.string(.shareLoading))
                    .frame(maxWidth: .infinity, minHeight: 160)
            case .signedOut:
                notice(model.string(.shareNoAccount), symbol: "icloud.slash")
            case .blocked:
                notice(model.string(.loginBlocked), symbol: "hand.raised.fill")
            case .failed(let reason):
                notice(reason, symbol: "exclamationmark.icloud")
            case .needsName:
                signInForm
            }
        }
        .task {
            if case .unknown = directory.membership {
                await directory.signIn(
                    displayName: settings.publisherName,
                    language: model.language
                )
            }
            if typedName.isEmpty { typedName = settings.publisherName }
        }
    }

    @ViewBuilder
    private var signInForm: some View {
        switch placement {
        case .screen:
            ScrollView { formBody.panel().padding(20) }
        case .inline:
            formBody
        }
    }

    private var formBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if placement == .screen {
                SectionEyebrow(text: model.string(.loginTitle))
            }

            Text(model.string(purpose))
                .font(.footnote)
                .foregroundStyle(palette.ash)

            TextField(model.string(.loginNamePlaceholder), text: $typedName)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { Task { await signIn() } }

            Text(model.string(.loginNameHint))
                .font(.caption)
                .foregroundStyle(palette.ash)

            if working {
                ProgressView().tint(palette.sea)
            } else {
                Button {
                    Task { await signIn() }
                } label: {
                    Label(model.string(.loginContinue), systemImage: "person.crop.circle.badge.checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.sea)
                .disabled(trimmed.count < 2)
            }

            Text(model.string(.loginPrivacy))
                .font(.caption2)
                .foregroundStyle(palette.ash)
        }
    }

    private var trimmed: String {
        typedName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func signIn() async {
        guard trimmed.count >= 2 else { return }
        working = true
        defer { working = false }
        // Kept in settings too, so the name is already filled in next time
        // and so the publish call has it without asking again.
        settings.publisherName = trimmed
        await directory.signIn(displayName: trimmed, language: model.language)
    }

    private func notice(_ text: String, symbol: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 34))
                .foregroundStyle(palette.ash)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(palette.ash)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
    }
}
