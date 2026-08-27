import SwiftUI

/// Routes other people have published, and the place you save one from.
///
/// Downloading a route copies it onto the phone, where it behaves like any
/// other: it works offline, it can be reversed, and its stories can be
/// expanded. The copy is yours — if the person who published it withdraws
/// it later, your copy stays.
struct SharedLibraryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var routes: RouteStore
    @EnvironmentObject private var cloud: CloudRouteService
    @EnvironmentObject private var directory: PublisherDirectory
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var saving: Set<String> = []
    @State private var message: String?

    var body: some View {
        // The library only opens for someone the directory knows, so that a
        // reported publisher can be taken out of it for everybody.
        PublisherGate(purpose: .loginPurposeLibrary) {
            libraryBody
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(model.string(.shareLibrary))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(model.string(.close)) { dismiss() }
            }
            if directory.membership.canUseLibrary {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await cloud.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel(model.string(.shareRefresh))
                }
            }
        }
    }

    private var libraryBody: some View {
        Group {
            switch cloud.state {
            case .idle, .loading:
                ProgressView(model.string(.shareLoading))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable:
                emptyState(model.string(.shareUnavailable), symbol: "lock.icloud")
            case .noAccount:
                emptyState(model.string(.shareNoAccount), symbol: "icloud.slash")
            case .failed(let reason):
                emptyState(reason, symbol: "exclamationmark.icloud")
            case .ready:
                if visible.isEmpty {
                    emptyState(model.string(.shareEmpty), symbol: "tray")
                } else {
                    list
                }
            }
        }
        .task {
            if cloud.state == .idle { await cloud.refresh() }
        }
        .refreshable {
            await cloud.refresh()
            await directory.refreshBlocked()
        }
    }

    /// Everything except what you have blocked yourself, and everything
    /// except what the moderator has barred.
    ///
    /// Two filters, because they are two different things. Your own block
    /// list is your judgement about your own library — Apple's rules on
    /// user-generated content require an app to offer exactly that,
    /// alongside the report button. The directory's list is the moderator's
    /// verdict, and it applies in every copy of the app.
    private var visible: [CloudRouteService.Listing] {
        cloud.listings.filter { listing in
            guard let creator = listing.creatorRecordName else { return true }
            return !settings.blockedPublishers.contains(creator)
                && !directory.isBlocked(creator)
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(model.string(.shareLibraryHint))
                    .font(.footnote)
                    .foregroundStyle(palette.ash)

                if let message {
                    Text(message).font(.caption).foregroundStyle(palette.sea)
                }

                ForEach(visible) { listing in
                    card(listing)
                }

                if !settings.blockedPublishers.isEmpty {
                    HStack {
                        Text(model.string(.shareBlockedCount, [
                            "n": String(settings.blockedPublishers.count)
                        ]))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                        Spacer(minLength: 0)
                        Button(model.string(.shareUnblockAll)) {
                            settings.blockedPublishers.removeAll()
                        }
                        .font(.caption)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
    }

    private func card(_ listing: CloudRouteService.Listing) -> some View {
        let alreadySaved = routes.contains(id: listing.routeID)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(listing.title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.quartz)
                if listing.isMine {
                    Badge(text: model.string(.importCustom), color: palette.shallow)
                }
            }

            if !listing.summary.isEmpty {
                Text(listing.summary)
                    .font(.footnote)
                    .foregroundStyle(palette.ash)
                    .lineLimit(3)
            }

            HStack(spacing: 10) {
                Label("\(listing.distanceKm) km", systemImage: TravelMode.of(listing.travelMode).symbol)
                Label("\(listing.highlightCount)", systemImage: "text.bubble")
                if !listing.regionName.isEmpty {
                    Label(listing.regionName, systemImage: "mappin.and.ellipse")
                }
            }
            .font(.caption)
            .foregroundStyle(palette.ash)

            if !listing.authorName.isEmpty {
                Text(model.string(.shareBy, ["name": listing.authorName]))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            }

            HStack(spacing: 12) {
                if alreadySaved {
                    Button(model.string(.shareRemove), role: .destructive) {
                        routes.remove(id: listing.routeID)
                    }
                    .font(.footnote)
                } else if saving.contains(listing.id) {
                    ProgressView().tint(palette.sea)
                } else {
                    Button {
                        Task { await save(listing) }
                    } label: {
                        Label(model.string(.shareSave), systemImage: "arrow.down.circle")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(palette.sea)
                }

                Spacer(minLength: 0)

                if listing.isMine {
                    Button(model.string(.shareWithdraw), role: .destructive) {
                        Task { _ = await cloud.withdraw(recordName: listing.id) }
                    }
                    .font(.caption)
                } else {
                    Menu {
                        Button(model.string(.shareReport), systemImage: "flag") {
                            Task {
                                await cloud.report(recordName: listing.id, reason: "user report")
                                message = model.string(.shareReported)
                            }
                        }
                        Button(model.string(.shareBlock), systemImage: "hand.raised", role: .destructive) {
                            guard let creator = listing.creatorRecordName else { return }
                            settings.blockedPublishers.insert(creator)
                            message = model.string(.shareBlocked)
                        }
                        .disabled(listing.creatorRecordName == nil)
                    } label: {
                        Label(model.string(.shareMore), systemImage: "ellipsis.circle")
                            .font(.caption)
                            .foregroundStyle(palette.ash)
                    }
                }
            }
        }
        .panel()
    }

    private func emptyState(_ text: String, symbol: String) -> some View {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func save(_ listing: CloudRouteService.Listing) async {
        saving.insert(listing.id)
        defer { saving.remove(listing.id) }
        guard let route = await cloud.fetchRoute(recordName: listing.id) else {
            message = model.string(.errorTitle)
            return
        }
        routes.add(route)
        message = model.string(.shareSaved)
    }
}
