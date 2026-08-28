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
    @StateObject private var collapse = CollapseState(scope: "shared")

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

    // ── Grouping ──────────────────────────────────────────────────────

    /// Shared routes by country, then region — the same shape as the home
    /// screen, so folding works the same way in both.
    ///
    /// A published route carries its country as a name and, since this
    /// version, as a code. Anything published earlier has neither, and
    /// lands in "Overig" rather than being hidden.
    struct SharedCountry {
        var key: String
        var name: String
        var code: String?
        var regions: [(name: String, listings: [CloudRouteService.Listing])]

        var count: Int { regions.reduce(0) { $0 + $1.listings.count } }

        var flag: String {
            guard let code, code.count == 2 else { return "🏳️" }
            var out = ""
            for scalar in code.uppercased().unicodeScalars {
                if let shifted = UnicodeScalar(127_397 + scalar.value) {
                    out.unicodeScalars.append(shifted)
                }
            }
            return out
        }
    }

    private var grouped: [SharedCountry] {
        let fallback = model.language == .nl ? "Overig" : "Elsewhere"
        var byCountry: [String: [CloudRouteService.Listing]] = [:]
        var codes: [String: String] = [:]

        for listing in visible {
            let name = listing.countryName.isEmpty ? fallback : listing.countryName
            byCountry[name, default: []].append(listing)
            if let code = listing.countryCode { codes[name] = code }
        }

        return byCountry.map { name, listings in
            var byRegion: [String: [CloudRouteService.Listing]] = [:]
            for listing in listings {
                let region = listing.regionName.isEmpty ? fallback : listing.regionName
                byRegion[region, default: []].append(listing)
            }
            let regions = byRegion
                .map { (name: $0.key, listings: $0.value.sorted { $0.publishedAt > $1.publishedAt }) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

            return SharedCountry(key: codes[name] ?? name, name: name, code: codes[name], regions: regions)
        }
        .sorted { a, b in
            // No coordinates here, so no distance to sort by. Yours first,
            // then alphabetical — predictable beats clever.
            let aIsOther = (a.name == fallback)
            let bIsOther = (b.name == fallback)
            if aIsOther != bIsOther { return bIsOther }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private func countrySection(_ country: SharedCountry, isNearest: Bool) -> some View {
        let folded = collapse.isCollapsed(country.key, distance: .infinity, isNearest: isNearest)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    collapse.toggle(country.key, currently: folded)
                }
            } label: {
                HStack(spacing: 10) {
                    Text(country.flag).font(.system(size: 20))
                    SectionEyebrow(text: country.name)
                    Spacer(minLength: 0)
                    Text("\(country.count)")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.ash)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.ash)
                        .rotationEffect(.degrees(folded ? 0 : 90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !folded {
                ForEach(country.regions, id: \.name) { region in
                    VStack(alignment: .leading, spacing: 10) {
                        if country.regions.count > 1 {
                            Text(region.name)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.quartz)
                        }
                        ForEach(region.listings) { listing in
                            card(listing)
                        }
                    }
                }
            }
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

                ForEach(Array(grouped.enumerated()), id: \.element.key) { position, country in
                    countrySection(country, isNearest: position == 0)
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
