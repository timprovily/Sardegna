import SwiftUI
import MapKit

/// Draw a route by tapping the map, then let the app go and find one.
///
/// The points you place are the constraint, not the route: they say where it
/// must go through, and the settings say what kind of road to take between
/// them. Two taps — a start and a finish — is enough for the whole thing to
/// work, which is deliberate: on a screen you are using while planning a
/// holiday, the shortest path to a result matters more than control over
/// every metre.
struct RouteBuilderView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var routes: RouteStore
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var builder: RouteBuilder
    @EnvironmentObject private var intelligence: IntelligenceService
    @EnvironmentObject private var cycleNodes: CycleNodeService
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    /// Handed back so the caller can open the finished route.
    var onCreated: (Route) -> Void

    @State private var points: [GeoPoint] = []
    @State private var name = ""
    /// Split in two because that is how the question is actually asked:
    /// fastest or twisty, and then how twisty.
    @State private var wantsCurvy = true
    @State private var curveLevel: RouteStyle.CurveLevel = .medium
    @State private var showingNodes = false
    @State private var camera: MapCameraPosition = .automatic
    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var showingSearch = false
    @State private var errorMessage: String?
    /// What is actually on screen, tracked as you pan. Used to bias a place
    /// search and to bound the cycle-node query.
    @State private var visibleRegion: MKCoordinateRegion?

    private var mode: TravelMode { TravelMode.of(settings.importMode) }

    private var style: RouteStyle {
        guard mode.supportsRouteStyle, wantsCurvy else { return .fastest }
        return curveLevel.style
    }

    var body: some View {
        VStack(spacing: 0) {
            map
            controls
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(model.string(.buildTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(model.string(.cancel)) {
                    builder.cancel()
                    dismiss()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingSearch = true } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel(model.string(.buildSearchPlaces))
            }
        }
        .sheet(isPresented: $showingSearch) { searchSheet }
        .alert(model.string(.errorTitle), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(model.string(.ok), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            location.requestOneShot()
            if let here = location.position {
                camera = .region(MKCoordinateRegion(
                    center: here.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
                ))
            }
        }
        .onChange(of: settings.importMode) { _, _ in
            // The node network is a cycling thing; leaving its pins on the
            // map after switching to the car would just be clutter.
            if !mode.isBicycle {
                showingNodes = false
                cycleNodes.clear()
            }
        }
    }

    // ── The map ───────────────────────────────────────────────────────

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if points.count > 1 {
                    // A straight line between your points, not the route —
                    // the route does not exist yet, and drawing a guess
                    // would be a lie about what has been worked out.
                    MapPolyline(coordinates: points.map(\.coordinate))
                        .stroke(
                            palette.ash.opacity(0.7),
                            style: StrokeStyle(lineWidth: 2, dash: [6, 6])
                        )
                }

                if showingNodes {
                    ForEach(cycleNodes.nodes) { node in
                        Annotation(node.ref, coordinate: node.coordinate, anchor: .center) {
                            Button {
                                points.append(node.point)
                            } label: {
                                NodePin(ref: node.ref)
                            }
                            .buttonStyle(.plain)
                        }
                        .annotationTitles(.hidden)
                    }
                }

                ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                    Annotation(label(for: index), coordinate: point.coordinate, anchor: .bottom) {
                        PointPin(
                            label: shortLabel(for: index),
                            color: color(for: index)
                        )
                    }
                    .annotationTitles(.hidden)
                }

                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .including([.publicTransport])))
            // Say out loud that the map takes the room the panel leaves.
            // Without it the first layout pass can hand a Map zero height,
            // which is what "CAMetalLayer ignoring invalid setDrawableSize
            // width=0 height=0" in the console is complaining about.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onTapGesture { screenPoint in
                guard let coordinate = proxy.convert(screenPoint, from: .local) else { return }
                points.append(GeoPoint(coordinate))
            }
            .onMapCameraChange { context in
                visibleRegion = context.region
            }
        }
    }

    private func label(for index: Int) -> String {
        if index == 0 { return model.string(.buildStart) }
        if index == points.count - 1 { return model.string(.buildFinish) }
        return model.string(.buildAddStop)
    }

    private func shortLabel(for index: Int) -> String {
        if index == 0 { return "A" }
        if index == points.count - 1 { return "B" }
        return "\(index)"
    }

    private func color(for index: Int) -> Color {
        if index == 0 { return palette.shallow }
        if index == points.count - 1 { return palette.porphyry }
        return palette.amber
    }

    // ── The panel ─────────────────────────────────────────────────────

    private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let progress = builder.progress {
                    working(progress)
                } else {
                    nameField
                    modePicker
                    if mode.supportsRouteStyle { stylePicker }
                    if mode.isBicycle { nodeToggle }
                    pointsRow
                    goButton
                }
            }
            .padding(18)
        }
        .frame(maxHeight: 400)
        .background(palette.slate)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.seam).frame(height: 1)
        }
    }

    private func working(_ progress: RouteBuilder.Progress) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView(value: progress.fraction, total: 1).tint(palette.sea)
            Text(progress.message)
                .font(.footnote)
                .foregroundStyle(palette.ash)
            Button(model.string(.aiCancel)) { builder.cancel() }
                .font(.footnote)
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionEyebrow(text: model.string(.buildNameQuestion))
            TextField(model.string(.buildNamePlaceholder), text: $name)
                .textFieldStyle(.roundedBorder)
        }
    }

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionEyebrow(text: model.string(.modePick))
            Picker("", selection: Binding(
                get: { settings.importMode },
                set: { settings.importMode = $0 }
            )) {
                ForEach(TravelMode.all) { option in
                    Label(option.label[model.language], systemImage: option.symbol)
                        .tag(option.id)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var stylePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionEyebrow(text: model.string(.buildStyle))

            Picker("", selection: $wantsCurvy) {
                Text(model.string(.buildFastest)).tag(false)
                Text(model.string(.buildCurvy)).tag(true)
            }
            .pickerStyle(.segmented)

            if wantsCurvy {
                Picker("", selection: $curveLevel) {
                    ForEach(RouteStyle.CurveLevel.allCases) { level in
                        Text(level.label(model.language)).tag(level)
                    }
                }
                .pickerStyle(.segmented)
            }

            Text(style.explanation(model.language))
                .font(.caption)
                .foregroundStyle(palette.ash)
        }
    }

    /// Offered on the bike setting only, and only worth switching on where
    /// the network exists — the Low Countries and the German and French
    /// border regions. Elsewhere it simply reports that it found nothing.
    private var nodeToggle: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $showingNodes) {
                Text(model.string(.nodesShow))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.quartz)
            }
            .tint(palette.sea)
            .onChange(of: showingNodes) { _, on in
                guard on, let visibleRegion else { return }
                Task { await cycleNodes.load(region: visibleRegion) }
            }

            if showingNodes {
                if cycleNodes.state == .loading {
                    ProgressView().tint(palette.sea)
                } else if let message = cycleNodes.message(model.language) {
                    Text(message).font(.caption).foregroundStyle(palette.ash)
                } else {
                    Text(model.string(.nodesHint))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                }

                Button(model.string(.nodesRefresh)) {
                    guard let visibleRegion else { return }
                    Task { await cycleNodes.load(region: visibleRegion) }
                }
                .font(.caption)
            }
        }
    }

    private var pointsRow: some View {
        HStack(spacing: 10) {
            if points.isEmpty {
                Text(model.string(.buildHint))
                    .font(.footnote)
                    .foregroundStyle(palette.ash)
            } else {
                Text(model.string(.buildPoints, ["n": String(points.count)]))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(palette.quartz)
                Spacer(minLength: 0)
                Button(model.string(.buildUndo)) { _ = points.popLast() }
                    .font(.caption)
                Button(model.string(.buildClear), role: .destructive) { points.removeAll() }
                    .font(.caption)
            }
        }
    }

    private var goButton: some View {
        VStack(spacing: 8) {
            if points.isEmpty, location.position != nil {
                Button(model.string(.buildUseMyLocation)) {
                    if let here = location.position { points.append(here) }
                }
                .font(.footnote)
            }

            Button {
                Task { await build() }
            } label: {
                Label(model.string(.buildGo), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.sea)
            .disabled(points.count < 2)
        }
    }

    private func build() async {
        let created = await builder.build(
            points: points,
            style: style,
            travelMode: settings.importMode,
            name: name,
            language: model.language,
            // The on-device model turns each Wikipedia article into one
            // spoken passage rather than three clipped sentences. When it is
            // not available the extract is used as before.
            useIntelligence: intelligence.availability.canRun ? intelligence : nil
        )
        guard let created else {
            errorMessage = builder.lastError
            return
        }
        routes.add(created)
        onCreated(created)
        dismiss()
    }

    // ── Searching for a place ─────────────────────────────────────────

    private var searchSheet: some View {
        NavigationStack {
            List {
                ForEach(searchResults, id: \.self) { item in
                    Button {
                        if let coordinate = item.placemark.location?.coordinate {
                            points.append(GeoPoint(coordinate))
                            camera = .region(MKCoordinateRegion(
                                center: coordinate,
                                span: MKCoordinateSpan(latitudeDelta: 0.15, longitudeDelta: 0.15)
                            ))
                        }
                        showingSearch = false
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "—")
                                .foregroundStyle(palette.quartz)
                            if let locality = item.placemark.locality {
                                Text(locality).font(.caption).foregroundStyle(palette.ash)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: model.string(.buildSearchPlaces))
            .onSubmit(of: .search) { Task { await search() } }
            .navigationTitle(model.string(.buildSearchPlaces))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.string(.close)) { showingSearch = false }
                }
            }
        }
    }

    private func search() async {
        guard !searchText.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = searchText
        if let visibleRegion { request.region = visibleRegion }
        let response = try? await MKLocalSearch(request: request).start()
        searchResults = response?.mapItems ?? []
    }

    // ── Pins ──────────────────────────────────────────────────────────

    private struct PointPin: View {
        @Environment(\.palette) private var palette
        let label: String
        let color: Color

        var body: some View {
            Text(label)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
                .shadow(radius: 3, y: 1)
        }
    }

    /// Deliberately the shape of the real thing: a green-bordered white
    /// square with a number in it, which is what the signs look like.
    private struct NodePin: View {
        let ref: String

        private let signGreen = Color(hex: 0x1B6B3A)

        var body: some View {
            Text(ref)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(signGreen)
                .frame(minWidth: 24, minHeight: 24)
                .padding(.horizontal, 3)
                .background(.white, in: RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(signGreen, lineWidth: 2)
                )
                .shadow(radius: 2, y: 1)
        }
    }
}
