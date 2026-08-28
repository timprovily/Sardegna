import SwiftUI

/// Who uses the shared library, and the switch that takes someone out of it.
///
/// Only reachable on the phone whose account id is in
/// `Features.moderatorRecordName`. Everything here can also be done in the
/// CloudKit Console — this exists so you do not have to open a laptop to
/// deal with a report.
struct ModerationView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var directory: PublisherDirectory
    @Environment(\.palette) private var palette

    @State private var entries: [PublisherDirectory.Entry] = []
    @State private var loading = true
    @State private var error: String?
    @State private var busy: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if loading {
                    ProgressView(model.string(.shareLoading)).tint(palette.sea)
                } else if let error {
                    Text(error).font(.footnote).foregroundStyle(palette.ash)
                } else if entries.isEmpty {
                    Text(model.string(.adminEmpty))
                        .font(.footnote)
                        .foregroundStyle(palette.ash)
                } else {
                    Text(model.string(.adminCount, ["n": String(entries.count)]))
                        .font(.footnote)
                        .foregroundStyle(palette.ash)
                    ForEach(entries) { entry in
                        row(entry)
                    }
                    Text(model.string(.adminBlockExplain))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                        .padding(.top, 6)
                }
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(model.string(.adminTitle))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ entry: PublisherDirectory.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(entry.displayName)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.quartz)
                if entry.blocked {
                    Badge(text: model.string(.adminBlockedBadge), color: palette.shallow)
                }
            }

            HStack(spacing: 10) {
                Label(model.string(.adminRoutes, ["n": String(entry.routeCount)]),
                      systemImage: "map")
                Label(entry.firstSeen.formatted(date: .abbreviated, time: .omitted),
                      systemImage: "calendar")
            }
            .font(.caption)
            .foregroundStyle(palette.ash)

            Text(entry.id)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.ash)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)

            if busy.contains(entry.id) {
                ProgressView().tint(palette.sea)
            } else if entry.id == directory.myRecordName {
                // Barring yourself would lock you out of the screen you are
                // standing on.
                Text(model.string(.adminYou))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            } else {
                let role: ButtonRole? = entry.blocked ? nil : .destructive
                Button(model.string(entry.blocked ? .adminUnblock : .adminBlock), role: role) {
                    Task { await toggle(entry) }
                }
                .font(.footnote)
            }
        }
        .panel()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        switch await directory.allPublishers(language: model.language) {
        case .ok(let found):
            entries = found
            error = nil
        case .failed(let reason):
            error = reason
        }
    }

    private func toggle(_ entry: PublisherDirectory.Entry) async {
        busy.insert(entry.id)
        defer { busy.remove(entry.id) }
        guard await directory.setBlocked(entry.id, blocked: !entry.blocked) else { return }
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index].blocked.toggle()
        }
    }
}
