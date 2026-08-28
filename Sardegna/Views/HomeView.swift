import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var routes: RouteStore
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var importer: GPXImporter
    @EnvironmentObject private var intelligence: IntelligenceService
    @Environment(\.palette) private var palette

    @State private var showingSettings = false
    @State private var showingImporter = false
    @State private var showingLibrary = false
    @State private var showingBuilder = false
    @State private var importedName = ""
    @State private var pendingFile: Data?
    @State private var importAlert: String?
    @State private var selected: Route?
    @StateObject private var collapse = CollapseState(scope: "library")

    private var countries: [RouteGrouping.CountryGroup] {
        RouteGrouping.group(routes.all, position: location.position, language: model.language)
    }

    private var entries: [RouteGrouping.Entry] {
        countries.flatMap { $0.regions }.flatMap { $0.entries }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                OverviewMap(entries: entries) { route in
                    selected = route
                }

                if !location.isAuthorized {
                    locationPrompt
                }

                ForEach(Array(countries.enumerated()), id: \.element.id) { position, country in
                    countrySection(country, isNearest: position == 0)
                }

                buildCard
                sharedLibraryCard
                importCard

                Text(model.string(.footerNote))
                    .font(.footnote)
                    .foregroundStyle(palette.ash)
                    .padding(.top, 4)
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle("Sardegna")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showingSettings = true
                    } label: {
                        Label(model.string(.settingsTitle), systemImage: "slider.horizontal.3")
                    }
                    Divider()
                    Button {
                        collapse.collapseAll(countries.map(\.collapseKey))
                    } label: {
                        Label(model.string(.homeCollapseAll),
                              systemImage: "rectangle.compress.vertical")
                    }
                    Button {
                        collapse.expandAll(countries.map(\.collapseKey))
                    } label: {
                        Label(model.string(.homeExpandAll),
                              systemImage: "rectangle.expand.vertical")
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel(model.string(.settingsTitle))
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    // Proves the audio path end to end before you set off:
                    // the right voice, at the right volume, through the car
                    // rather than the phone.
                    model.speech.speakNow(
                        SpokenItem(
                            title: model.string(.audioTest),
                            body: model.string(.testText),
                            source: .system
                        )
                    )
                } label: {
                    Label(model.string(.audioTest), systemImage: "speaker.wave.2.fill")
                }
            }
        }
        .navigationDestination(item: $selected) { route in
            RouteDetailView(route: route)
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack { SettingsView() }
        }
        .sheet(isPresented: $showingLibrary) {
            NavigationStack { SharedLibraryView() }
        }
        .sheet(isPresented: $showingBuilder) {
            NavigationStack {
                RouteBuilderView { created in selected = created }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: Self.gpxTypes,
            allowsMultipleSelection: false
        ) { result in
            handleFile(result)
        }
        .alert(model.string(.errorTitle), isPresented: Binding(
            get: { importAlert != nil },
            set: { if !$0 { importAlert = nil } }
        )) {
            Button(model.string(.ok), role: .cancel) {}
        } message: {
            Text(importAlert ?? "")
        }
        .task {
            location.requestOneShot()
        }
    }

    // ── Pieces ────────────────────────────────────────────────────────

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionEyebrow(text: model.string(.headerEyebrow))
            if !routes.loadFailures.isEmpty {
                Text("⚠︎ " + routes.loadFailures.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(palette.porphyry)
            }
        }
    }

    private var locationPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.string(.regionNoLocation))
                .font(.subheadline)
                .foregroundStyle(palette.quartz)
            Button(model.string(.detailStart)) {
                location.requestPermission()
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.sea)
        }
        .panel()
    }

    private func countrySection(_ country: RouteGrouping.CountryGroup,
                                isNearest: Bool) -> some View {
        let folded = collapse.isCollapsed(country.collapseKey,
                                          distance: country.distance,
                                          isNearest: isNearest)
        return VStack(alignment: .leading, spacing: 14) {
            countryHeader(country, folded: folded, isNearest: isNearest)

            if !folded {
                ForEach(country.regions) { region in
                    VStack(alignment: .leading, spacing: 10) {
                        if country.regions.count > 1 || region.name != country.name {
                            Text(region.name)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.quartz)
                        }
                        ForEach(region.entries) { entry in
                            Button {
                                selected = entry.route
                            } label: {
                                RouteCard(entry: entry)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    /// Tapping the header folds the country away. The count and the
    /// distance stay visible while it is closed, so a folded section still
    /// tells you what is in it and how far off it is.
    private func countryHeader(_ country: RouteGrouping.CountryGroup,
                               folded: Bool,
                               isNearest: Bool) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                collapse.toggle(country.collapseKey, currently: folded)
            }
        } label: {
            HStack(spacing: 10) {
                Text(country.flag).font(.system(size: 20))

                VStack(alignment: .leading, spacing: 2) {
                    SectionEyebrow(text: country.name)
                    if country.distance.isFinite {
                        Text(Geo.proximityLabel(country.distance, model.language))
                            .font(.caption)
                            .foregroundStyle(isNearest ? palette.shallow : palette.ash)
                    }
                }

                Spacer(minLength: 0)

                Text("\(country.routeCount)")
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
        .accessibilityLabel(country.name)
        .accessibilityValue(folded ? model.string(.homeExpandAll) : model.string(.homeCollapseAll))
    }

    private var buildCard: some View {
        Button {
            showingBuilder = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.system(size: 18))
                    .foregroundStyle(palette.porphyry)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.string(.buildTitle))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                    Text(model.string(.buildHint))
                        .font(.footnote)
                        .foregroundStyle(palette.ash)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(palette.ash)
            }
            .panel()
        }
        .buttonStyle(.plain)
    }

    private var sharedLibraryCard: some View {
        Button {
            showingLibrary = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.2.wave.2.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(palette.sea)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.string(.shareLibrary))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                    Text(model.string(.shareLibraryHint))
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
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionEyebrow(text: model.string(.importLabel))
            Text(model.string(.importHint))
                .font(.footnote)
                .foregroundStyle(palette.ash)

            Picker(model.string(.modePick), selection: Binding(
                get: { settings.importMode },
                set: { settings.importMode = $0 }
            )) {
                ForEach(TravelMode.all) { mode in
                    Label(mode.label[model.language], systemImage: mode.symbol).tag(mode.id)
                }
            }
            .pickerStyle(.segmented)

            if let progress = importer.progress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress.fraction ?? 0, total: 1)
                        .tint(palette.sea)
                        .opacity(progress.fraction == nil ? 0.4 : 1)
                    Text(progress.message)
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                }
            } else {
                Button {
                    showingImporter = true
                } label: {
                    Label(model.string(.importLabel), systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.sea)
            }
        }
        .panel()
    }

    // ── File handling ─────────────────────────────────────────────────

    /// Some exporters hand out `application/gpx+xml`, some plain XML, and
    /// a few nothing at all — so the picker accepts the declared type, XML
    /// and a bare file extension, rather than turning away a valid track.
    private static var gpxTypes: [UTType] {
        var types: [UTType] = [.xml, .data]
        if let gpx = UTType(filenameExtension: "gpx") { types.insert(gpx, at: 0) }
        return types
    }

    private func handleFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure(let error) = result { importAlert = error.localizedDescription }
            return
        }

        // A file picked from iCloud Drive or another app arrives
        // security-scoped; without this the read fails with a permissions
        // error that reads like a corrupt file.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            importAlert = model.string(.errorTitle)
            return
        }
        let name = url.deletingPathExtension().lastPathComponent

        Task {
            let route = await importer.build(
                from: data,
                language: model.language,
                fallbackName: name,
                travelMode: settings.importMode,
                useIntelligence: intelligence.availability.canRun ? intelligence : nil
            )
            if let route {
                routes.add(route)
                if route.highlights.isEmpty {
                    importAlert = model.string(.importNoHighlights)
                }
                selected = route
            } else if let error = importer.lastError {
                importAlert = error
            }
        }
    }
}

/// One row in the route list.
struct RouteCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    let entry: RouteGrouping.Entry

    private var route: Route { entry.route }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Palette.routeColor(entry.colorIndex))
                .frame(width: 4)
                .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(route.name[model.language])
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                        .multilineTextAlignment(.leading)
                    if route.isCustom {
                        Badge(text: model.string(.importCustom), color: palette.shallow)
                    }
                    if route.isShared {
                        Badge(text: model.string(.shareBadge), color: palette.amber)
                    }
                }

                Text(route.summary[model.language])
                    .font(.footnote)
                    .foregroundStyle(palette.ash)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 10) {
                    Label("\(route.distanceKm) km", systemImage: route.mode.symbol)
                    Label(durationText, systemImage: "clock")
                    Label("\(route.highlights.count)", systemImage: "text.bubble")
                    if entry.distance.isFinite {
                        Label(Geo.proximityLabel(entry.distance, model.language), systemImage: "location")
                    }
                }
                .font(.caption)
                .foregroundStyle(palette.ash)
                .labelStyle(.titleAndIcon)
            }

            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(palette.ash)
        }
        .panel()
    }

    private var durationText: String {
        let hours = route.durationMinutes / 60
        let minutes = route.durationMinutes % 60
        if hours == 0 { return "\(minutes) min" }
        return minutes == 0 ? "\(hours) u" : "\(hours) u \(minutes)"
    }
}
