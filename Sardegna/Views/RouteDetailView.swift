import SwiftUI
import MapKit

struct RouteDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var routes: RouteStore
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var stories: StoryStore
    @EnvironmentObject private var regionFacts: RegionFactsStore
    @EnvironmentObject private var writer: StoryWriter
    @EnvironmentObject private var cloud: CloudRouteService
    @EnvironmentObject private var publishers: PublisherDirectory
    @EnvironmentObject private var intelligence: IntelligenceService
    @EnvironmentObject private var edits: RouteEditStore
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    let route: Route

    @State private var reversed = false
    @State private var weather: WeatherService.Snapshot?
    @State private var images: [String: URL] = [:]
    @State private var confirmDelete = false
    @State private var confirmWithdraw = false
    @State private var shareMessage: String?
    @State private var renaming = false
    @State private var nameDraft = ""


    /// The stored version of this route, so an edit made here — changing
    /// the travel mode, publishing it — is reflected straight away rather
    /// than after backing out and coming in again.
    private var live: Route {
        routes.route(id: route.id) ?? route
    }

    /// The route as it will actually be driven — reversed if you asked for
    /// that, and with your own changes to its places laid over the top.
    ///
    /// Applying the edits here rather than deeper down means one place
    /// decides what "this route" means, and everything downstream — the
    /// map, the story list, the drive itself — sees the same thing.
    private var effective: Route {
        let base = reversed ? Reverse.route(live, model.language) : live
        return applyEdits(to: base)
    }

    /// Lays the edit layer over a route: renamed and replaced places take
    /// effect, added ones appear, removed ones drop out entirely. A removed
    /// place is only kept visible inside the points screen, where you can
    /// put it back; everywhere else it is simply gone.
    private func applyEdits(to route: Route) -> Route {
        let layer = edits.layer(for: route.storyKeyID)
        guard !layer.isEmpty else { return route }
        var copy = route
        copy.highlights = layer
            .apply(to: route.highlights)
            .filter { !layer.removed.contains($0.id) }
        return copy
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                RouteMap(
                    route: effective,
                    line: effective.skeleton,
                    highlights: effective.highlights
                )
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(palette.seam, lineWidth: 1)
                )

                headline
                startButton
                statsPanel

                if let weather { weatherPanel(weather) }
                if effective.isCustom || effective.isShared { modePanel }

                reversePanel
                highlightsPanel

                if let dining = effective.dining, !dining.isEmpty {
                    DiningPanel(stops: dining)
                }

                factsPanel
                intelligencePanel
                storiesPanel
                sharePanel

                if live.isCustom || live.isShared { deleteButton }
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(route.name[model.language])
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadExtras() }
        .alert(model.string(.importDeleteConfirm), isPresented: $confirmDelete) {
            Button(model.string(.delete), role: .destructive) {
                routes.remove(id: route.id)
                dismiss()
            }
            Button(model.string(.cancel), role: .cancel) {}
        }
        .alert(model.string(.shareWithdrawConfirm), isPresented: $confirmWithdraw) {
            Button(model.string(.shareWithdraw), role: .destructive) {
                Task {
                    if let recordName = live.cloudRecordName,
                       await cloud.withdraw(recordName: recordName) {
                        routes.markWithdrawn(id: route.id)
                        shareMessage = nil
                    }
                }
            }
            Button(model.string(.cancel), role: .cancel) {}
        }
        .alert(model.string(.renameTitle), isPresented: $renaming) {
            TextField(model.string(.buildNamePlaceholder), text: $nameDraft)
            Button(model.string(.renameSave)) {
                routes.rename(id: route.id, to: nameDraft)
            }
            Button(model.string(.cancel), role: .cancel) {}
        }
    }

    // ── Sections ──────────────────────────────────────────────────────

    private var headline: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if live.isCustom { Badge(text: model.string(.importCustom), color: palette.shallow) }
                if live.isShared { Badge(text: model.string(.shareBadge), color: palette.amber) }
                if reversed { Badge(text: model.string(.reverseBadge), color: palette.porphyry) }
            }
            Text(effective.summary[model.language])
                .font(.body)
                .foregroundStyle(palette.quartz)
            if let author = live.authorName, !author.isEmpty {
                Text(model.string(.shareBy, ["name": author]))
                    .font(.footnote)
                    .foregroundStyle(palette.ash)
            }
            if live.sourceLanguage != nil {
                Text(model.string(.importSingleLang))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            }
            if routes.contains(id: route.id) {
                Button {
                    nameDraft = live.name[model.language]
                    renaming = true
                } label: {
                    Label(model.string(.renameAction), systemImage: "pencil")
                        .font(.footnote)
                }
            }
        }
    }

    private var startButton: some View {
        VStack(spacing: 10) {
            Button {
                model.startDrive(effective)
            } label: {
                Label(model.string(.detailStart), systemImage: "play.fill")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.porphyry)

            Button {
                openInMaps(target: mapsTarget)
            } label: {
                Label(mapsTargetLabel, systemImage: "map")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(palette.sea)

            Button(mapsAlternateLabel) {
                openInMaps(target: mapsTarget == .start ? .finish : .start)
            }
            .font(.footnote)
            .foregroundStyle(palette.ash)
        }
    }

    private var statsPanel: some View {
        HStack(spacing: 0) {
            stat(model.string(.detailDistance), "\(effective.distanceKm) km")
            divider
            stat(model.string(.detailDuration), durationText)
            divider
            stat(model.string(.detailStories), "\(effective.highlights.count)")
        }
        .panel()
    }

    private var divider: some View {
        Rectangle().fill(palette.seam).frame(width: 1, height: 34)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.quartz)
            Text(label)
                .font(.caption)
                .foregroundStyle(palette.ash)
        }
        .frame(maxWidth: .infinity)
    }

    private var durationText: String {
        let hours = effective.durationMinutes / 60
        let minutes = effective.durationMinutes % 60
        if hours == 0 { return "\(minutes) min" }
        return minutes == 0 ? "\(hours) u" : "\(hours) u \(minutes)"
    }

    private func weatherPanel(_ snapshot: WeatherService.Snapshot) -> some View {
        let described = WeatherCode.describe(snapshot.code, model.language)
        let golden = GoldenHour(sunset: snapshot.sunset, durationMinutes: effective.durationMinutes)

        return VStack(alignment: .leading, spacing: 12) {
            SectionEyebrow(text: model.string(.weatherTitle))

            HStack(spacing: 14) {
                Image(systemName: described.symbol)
                    .font(.system(size: 30))
                    .foregroundStyle(palette.amberSoft)
                    .symbolRenderingMode(.hierarchical)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(snapshot.temperatureC.rounded()))°C · \(described.text)")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                    Text("\(Int(snapshot.windKmh.rounded())) km/u")
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    if let sunrise = snapshot.sunrise {
                        Label(time(sunrise), systemImage: "sunrise")
                    }
                    if let sunset = snapshot.sunset {
                        Label(time(sunset), systemImage: "sunset")
                    }
                }
                .font(.caption)
                .foregroundStyle(palette.ash)
            }

            if let golden {
                // The reasoning: the best light on these roads is the hour
                // before sunset, and every one of these routes ends
                // somewhere worth seeing in it.
                Divider().overlay(palette.seam)
                if golden.isPast {
                    Text(model.string(.weatherTooLate))
                        .font(.footnote)
                        .foregroundStyle(palette.ash)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.string(.weatherDepart, ["time": time(golden.depart)]))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.amber)
                        Text(model.string(.weatherDepartHint))
                            .font(.footnote)
                            .foregroundStyle(palette.ash)
                    }
                }
            }
        }
        .panel()
    }

    private var modePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionEyebrow(text: model.string(.modePick))
            Picker("", selection: Binding(
                get: { live.travelMode ?? TravelMode.defaultID },
                set: { newMode in
                    var updated = live
                    updated.travelMode = newMode
                    // The trigger radius is a property of how fast you are
                    // going, so switching mode has to move it on every
                    // place — otherwise a walking route still announces
                    // things nine hundred metres out.
                    let mode = TravelMode.of(newMode)
                    updated.highlights = updated.highlights.map { highlight in
                        var copy = highlight
                        copy.radius = mode.highlightRadius
                        return copy
                    }
                    updated.durationMinutes = Int(
                        (Double(updated.distanceKm) / mode.typicalSpeedKmh * 60).rounded()
                    )
                    routes.add(updated)
                }
            )) {
                ForEach(TravelMode.all) { mode in
                    Label(mode.label[model.language], systemImage: mode.symbol).tag(mode.id)
                }
            }
            .pickerStyle(.segmented)
        }
        .panel()
    }

    private var reversePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $reversed) {
                Text(reversed ? model.string(.reverseUndo) : model.string(.reverseDo))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.quartz)
            }
            .tint(palette.sea)

            if reversed {
                Text(model.string(.reverseNote))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            }
        }
        .panel()
    }

    private var highlightsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionEyebrow(text: model.string(.detailStories))
                Spacer(minLength: 0)
                if edits.isEdited(live.storyKeyID) {
                    Badge(text: model.string(.pointsEdited), color: palette.amber)
                }
            }

            NavigationLink {
                RoutePointsView(route: effective,
                                edits: edits,
                                enrichment: model.enrichment,
                                language: model.language)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 17))
                        .foregroundStyle(palette.sea)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.string(.pointsOpen))
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.quartz)
                        Text(model.string(.pointsOpenHint))
                            .font(.footnote)
                            .foregroundStyle(palette.ash)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(palette.ash)
                }
                .panel()
            }
            .buttonStyle(.plain)

            ForEach(Array(effective.highlights.enumerated()), id: \.element.id) { index, highlight in
                HighlightRow(
                    index: index + 1,
                    highlight: highlight,
                    name: highlight.name[model.language],
                    kind: highlight.kind,
                    imageURL: images[highlight.id],
                    triggerLabel: model.string(.detailTriggerAt, ["m": String(Int(highlight.radius))]),
                    script: displayScript(for: highlight)
                )
            }
        }
    }

    /// Weetjes follow the region, not the app's name. A route outside
    /// Sardinia gets its own set, fetched once at home and kept on the
    /// phone; a region the app knows nothing about simply gets silence,
    /// which is better than a remark about Sardinian cheese while you ride
    /// past a Frisian lake.
    private var factsPanel: some View {
        let language = model.language
        let region = RegionFactsStore.regionName(for: effective, language: language)
        let bundled = RegionFactsStore.isSardinian(effective)
        let count = regionFacts.count(for: effective, language: language)
        let busy = regionFacts.working == RegionFactsStore.key(for: effective, language: language)

        return VStack(alignment: .leading, spacing: 10) {
            SectionEyebrow(text: model.string(.factsTitle))

            Text(
                bundled ? model.string(.factsBundled, ["region": region])
                : count > 0 ? model.string(.factsHave, ["n": String(count), "region": region])
                : model.string(.factsNone, ["region": region])
            )
            .font(.footnote)
            .foregroundStyle(palette.ash)

            if !bundled {
                if busy {
                    ProgressView(model.string(.factsWorking)).tint(palette.sea)
                } else {
                    Button(count == 0 ? model.string(.factsGet) : model.string(.factsRedo)) {
                        Task {
                            await regionFacts.fetch(
                                for: effective,
                                language: language,
                                model: settings.aiModel,
                                enrichment: model.enrichment
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(palette.sea)
                }

                if !KeyStore.hasKey {
                    Text(model.string(.factsNoKey))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                }
                if let message = regionFacts.lastMessage {
                    Text(message).font(.caption).foregroundStyle(palette.ash)
                }
            }
        }
        .panel()
    }

    /// The on-device model, offered only where it can actually run.
    ///
    /// It is the better answer for an imported route: the script there is a
    /// Wikipedia summary cut off after three sentences, and turning that into
    /// a written passage costs nothing, needs no key and works in a dead
    /// zone. On the bundled routes it is not offered at all — those scripts
    /// were written by hand and a three-billion-parameter model would only
    /// make them blander.
    private var intelligencePanel: some View {
        let canRewrite = routes.contains(id: route.id)
            && effective.highlights.contains { $0.wikipedia != nil }

        return Group {
            if canRewrite {
                VStack(alignment: .leading, spacing: 10) {
                    SectionEyebrow(text: model.string(.intelligenceTitle))
                    Text(model.string(.intelligenceExplain))
                        .font(.caption)
                        .foregroundStyle(palette.ash)

                    if let progress = intelligence.progress {
                        ProgressView(
                            value: Double(progress.done),
                            total: Double(max(1, progress.total))
                        )
                        .tint(palette.sea)
                        Text("\(model.string(.intelligenceWorking)) \(progress.message)")
                            .font(.caption)
                            .foregroundStyle(palette.ash)
                        Button(model.string(.aiCancel)) { intelligence.cancel() }
                            .font(.footnote)
                    } else if intelligence.availability.canRun {
                        Button {
                            Task {
                                if let rewritten = await intelligence.rewrite(
                                    route: live,
                                    language: model.language,
                                    enrichment: model.enrichment
                                ) {
                                    routes.replace(rewritten)
                                }
                            }
                        } label: {
                            Label(model.string(.intelligenceRun), systemImage: "sparkles")
                        }
                        .buttonStyle(.bordered)
                        .tint(palette.sea)
                    } else {
                        Text(intelligence.explanation(model.language))
                            .font(.caption)
                            .foregroundStyle(palette.ash)
                    }

                    if let result = intelligence.lastResult {
                        Text(result).font(.caption).foregroundStyle(palette.ash)
                    }
                }
                .panel()
            }
        }
    }

    private var storiesPanel: some View {
        let language = model.language
        let count = stories.count(for: effective, language: language)
        let total = effective.highlights.count

        return VStack(alignment: .leading, spacing: 10) {
            SectionEyebrow(text: model.string(.aiStoriesTitle))

            Text(
                count == 0 ? model.string(.aiNone)
                : count == total ? model.string(.aiAll, ["total": String(total)])
                : model.string(.aiSome, ["n": String(count), "total": String(total)])
            )
            .font(.footnote)
            .foregroundStyle(palette.ash)

            if let progress = writer.progress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(progress.done), total: Double(max(1, progress.total)))
                        .tint(palette.sea)
                    Text("\(model.string(.aiWorking)) \(progress.message)")
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                    Button(model.string(.aiCancel)) { writer.cancel() }
                        .font(.footnote)
                }
            } else if KeyStore.hasKey {
                HStack {
                    Button(count == 0 ? model.string(.aiGenerate) : model.string(.aiRegenerate)) {
                        Task {
                            if count == total { stories.clear(route: effective, language: language) }
                            await writer.write(route: effective, language: language, model: settings.aiModel)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.sea)
                    Spacer()
                }
                Text(model.string(.aiOfflineNote))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            } else {
                Text(model.string(.aiExplain))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
                NavigationLink(model.string(.aiNeedKey)) { SettingsView() }
                    .font(.footnote)
            }

            if let result = writer.lastResult {
                Text(result).font(.caption).foregroundStyle(palette.ash)
            }
        }
        .panel()
    }

    private var sharePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionEyebrow(text: model.string(.shareTitle))
            if cloud.isAvailable {
                Text(model.string(.shareExplain))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            }

            if !cloud.isAvailable {
                Text(model.string(.shareUnavailable))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            } else if let recordName = live.cloudRecordName, !recordName.isEmpty {
                Label(model.string(.sharePublished), systemImage: "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(palette.sea)
                Button(model.string(.shareWithdraw), role: .destructive) {
                    confirmWithdraw = true
                }
                .font(.footnote)
            } else if cloud.isPublishing {
                ProgressView(model.string(.sharePublishing)).tint(palette.sea)
            } else {
                // Same door as the library: nothing goes up under a name
                // the directory has not recorded, so a route can always be
                // traced back to an account that can be barred.
                PublisherGate(purpose: .loginPurposePublish, placement: .inline) {
                    publishButton
                }
            }

            if let shareMessage {
                Text(shareMessage).font(.caption).foregroundStyle(palette.ash)
            }
        }
        .panel()
    }

    private var publishButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            if case .member(let name) = publishers.membership {
                Text(model.string(.loginSignedInAs, ["name": name]))
                    .font(.caption)
                    .foregroundStyle(palette.ash)
            }
            Button {
                Task {
                    let result = await cloud.publish(
                        live,
                        authorName: settings.publisherName,
                        language: model.language
                    )
                    switch result {
                    case .published(let recordName):
                        if routes.contains(id: route.id) {
                            routes.markPublished(
                                id: route.id,
                                recordName: recordName,
                                authorName: settings.publisherName
                            )
                        }
                        // Counts one against your name in the directory, so
                        // the moderator's list shows who is contributing
                        // what.
                        await publishers.recordPublication()
                        shareMessage = model.string(.sharePublished)
                    case .failed(let message):
                        shareMessage = message
                    }
                }
            } label: {
                Label(model.string(.sharePublish), systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(palette.sea)
        }
    }

    private var deleteButton: some View {
        Button(model.string(.importDelete), role: .destructive) {
            confirmDelete = true
        }
        .font(.footnote)
        .frame(maxWidth: .infinity)
    }

    // ── Behaviour ─────────────────────────────────────────────────────

    /// The hand-written script, or the expanded one where it exists, with
    /// left and right flipped when the route is being driven backwards.
    private func displayScript(for highlight: Highlight) -> String {
        let language = model.language
        let expanded = stories.story(
            routeID: effective.storyKeyID,
            highlightID: highlight.id,
            language: language
        )
        let text = expanded ?? highlight.script[language]
        return reversed ? Reverse.flipDirections(text, language) : text
    }

    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = model.language.locale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func loadExtras() async {
        if let start = effective.start {
            weather = await WeatherService.shared.snapshot(at: start)
        }
        guard settings.onlineExtras else { return }
        for highlight in effective.highlights {
            guard let title = highlight.wikipedia?[model.language] else { continue }
            if let url = await model.enrichment.image(title: title, language: model.language) {
                images[highlight.id] = url
            }
        }
    }

    // ── Opening Apple Maps ────────────────────────────────────────────

    private enum MapsTarget { case start, finish }

    /// The test is not "how far am I from the start", but "am I on the
    /// route". That difference matters: standing halfway along, you want
    /// the finish, not a trip back to the beginning.
    private var mapsTarget: MapsTarget {
        guard let position = location.position, !effective.skeleton.isEmpty else { return .start }
        let offLine = Geo.distanceToPolyline(position, effective.skeleton)
        return offLine > 1_500 ? .start : .finish
    }

    private var mapsTargetLabel: String {
        switch mapsTarget {
        case .start:
            if let position = location.position, let start = effective.start {
                let away = Geo.proximityLabel(Geo.distance(position, start), model.language)
                return "\(model.string(.detailNavToStart)) · \(away)"
            }
            return model.string(.detailNavToStart)
        case .finish:
            return model.string(.detailNavToEnd)
        }
    }

    private var mapsAlternateLabel: String {
        mapsTarget == .start
            ? model.string(.detailNavToEndAlt)
            : model.string(.detailNavToStartAlt)
    }

    private func openInMaps(target: MapsTarget) {
        let point = target == .start ? effective.start : effective.finish
        guard let point else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
        item.name = effective.name[model.language]
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: launchMode
        ])
    }

    private var launchMode: String {
        switch effective.mode.id {
        case "walk", "bike": return MKLaunchOptionsDirectionsModeWalking
        default: return MKLaunchOptionsDirectionsModeDriving
        }
    }
}

// ── Rows ──────────────────────────────────────────────────────────────

private struct HighlightRow: View {
    @Environment(\.palette) private var palette

    let index: Int
    let highlight: Highlight
    let name: String
    let kind: String
    let imageURL: URL?
    let triggerLabel: String
    let script: String

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Text("\(index)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.ink)
                    .frame(width: 24, height: 24)
                    .background(palette.amberSoft, in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                    Text(triggerLabel)
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                }

                Spacer(minLength: 0)

                // Same link as the drive screen's Send button: the iOS
                // share row, where the Tesla app sits, rather than Apple
                // Maps on this phone.
                ShareLink(
                    item: DriveView.mapLink(for: highlight),
                    subject: Text(name),
                    message: Text(name)
                ) {
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(palette.ink.opacity(0.35), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.sea)

                if let imageURL {
                    AsyncImage(url: imageURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(palette.seam)
                    }
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            Text(script)
                .font(.footnote)
                .foregroundStyle(palette.ash)
                .lineLimit(expanded ? nil : 3)
                .onTapGesture { withAnimation { expanded.toggle() } }
        }
        .panel()
    }
}

/// A small curated list of places to eat, closer to a printed city guide
/// than to a review site. Whichever meal the current time falls into is
/// picked out; the others stay visible but dimmed, so you can plan for
/// later in the day too.
private struct DiningPanel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    let stops: [DiningStop]

    var body: some View {
        let active = DiningStop.Meal.current()
        return VStack(alignment: .leading, spacing: 12) {
            SectionEyebrow(text: model.string(.diningTitle))

            ForEach(stops.sorted { $0.meal.sortOrder < $1.meal.sortOrder }) { stop in
                let isNow = stop.meal == active
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: stop.meal.symbol)
                            .foregroundStyle(palette.amber)
                        Text(stop.meal.label(model.language))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.amber)
                        if isNow {
                            Badge(text: model.string(.diningNow), color: palette.amber)
                        }
                        Spacer(minLength: 0)
                        Text(stop.price)
                            .font(.caption)
                            .foregroundStyle(palette.ash)
                    }

                    Text(stop.name[model.language])
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                    Text("\(stop.town[model.language]) · \(stop.specialty[model.language])")
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                    Text(stop.tip[model.language])
                        .font(.footnote)
                        .foregroundStyle(palette.ash)

                    Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: stop.coordinate))
                        item.name = stop.name[model.language]
                        item.openInMaps()
                    } label: {
                        Label(model.string(.detailOpenMaps), systemImage: "arrow.up.forward")
                            .font(.caption)
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.ink.opacity(0.4))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isNow ? palette.amber : palette.seam, lineWidth: isNow ? 1.5 : 1)
                )
                .opacity(isNow || active == nil ? 1 : 0.62)
            }
        }
        .panel()
    }
}
