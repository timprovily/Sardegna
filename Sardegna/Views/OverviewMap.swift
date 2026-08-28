import SwiftUI
import MapKit

/// All the routes at once, each in its own colour.
///
/// The point of this map is planning rather than navigating: it shows in
/// one glance which side of the island a route is on, so you can work out
/// which day suits which corner before opening anything. Tapping a name in
/// the legend opens that route.
struct OverviewMap: View {
    @Environment(\.palette) private var palette
    @EnvironmentObject private var model: AppModel

    let entries: [RouteGrouping.Entry]
    var height: CGFloat = 240
    var onSelect: (Route) -> Void

    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Map(position: $camera) {
                ForEach(entries) { entry in
                    let coordinates = entry.route.skeleton.map(\.coordinate)
                    if coordinates.count > 1 {
                        MapPolyline(coordinates: coordinates)
                            .stroke(
                                Palette.routeColor(entry.colorIndex),
                                style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
                            )
                    }
                }
                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(palette.seam, lineWidth: 1)
            )
            .onAppear { fitAll() }
            .onChange(of: entries.count) { _, _ in fitAll() }

            legend
        }
    }

    private var legend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(entries) { entry in
                    Button {
                        onSelect(entry.route)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Palette.routeColor(entry.colorIndex))
                                .frame(width: 9, height: 9)
                            Text(entry.route.name[model.language])
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(palette.slate, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.seam, lineWidth: 1))
                        .foregroundStyle(palette.quartz)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 1)
        }
    }

    /// Frames every line on screen with a little breathing room.
    private func fitAll() {
        let points = entries.flatMap { $0.route.skeleton }
        guard !points.isEmpty else { return }

        let latitudes = points.map(\.lat)
        let longitudes = points.map(\.lon)
        guard let minLat = latitudes.min(), let maxLat = latitudes.max(),
              let minLon = longitudes.min(), let maxLon = longitudes.max()
        else { return }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.06, (maxLat - minLat) * 1.35),
            longitudeDelta: max(0.06, (maxLon - minLon) * 1.35)
        )
        camera = .region(MKCoordinateRegion(center: center, span: span))
    }
}

/// One route's line, used on the detail screen and behind the drive
/// screen. Draws the highlights as pins and, while driving, the manoeuvre
/// you are approaching.
struct RouteMap: View {
    @Environment(\.palette) private var palette
    @EnvironmentObject private var model: AppModel

    let route: Route
    var line: [GeoPoint]
    var highlights: [Highlight]
    var playedIDs: Set<String> = []
    var skippedIDs: Set<String> = []

    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera) {
            let coordinates = line.map(\.coordinate)
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates)
                    .stroke(palette.sea, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }

            ForEach(highlights) { highlight in
                Annotation(
                    highlight.name[model.language],
                    coordinate: highlight.coordinate,
                    anchor: .bottom
                ) {
                    HighlightPin(
                        kind: highlight.kind,
                        state: state(of: highlight),
                        palette: palette
                    )
                }
                .annotationTitles(.hidden)
            }

            if let start = route.start {
                Marker("", systemImage: "flag.fill", coordinate: start.coordinate)
                    .tint(palette.shallow)
            }
            if let finish = route.finish {
                Marker("", systemImage: "flag.checkered", coordinate: finish.coordinate)
                    .tint(palette.porphyry)
            }

            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .onAppear { frame() }
        .onChange(of: line.count) { _, _ in frame() }
    }

    private enum PinState { case pending, played, skipped }

    private func state(of highlight: Highlight) -> PinState {
        if skippedIDs.contains(highlight.id) { return .skipped }
        if playedIDs.contains(highlight.id) { return .played }
        return .pending
    }

    private func frame() {
        let points = line.isEmpty ? route.skeleton : line
        guard !points.isEmpty else { return }
        let latitudes = points.map(\.lat)
        let longitudes = points.map(\.lon)
        guard let minLat = latitudes.min(), let maxLat = latitudes.max(),
              let minLon = longitudes.min(), let maxLon = longitudes.max()
        else { return }

        camera = .region(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(
                    latitude: (minLat + maxLat) / 2,
                    longitude: (minLon + maxLon) / 2
                ),
                span: MKCoordinateSpan(
                    latitudeDelta: max(0.02, (maxLat - minLat) * 1.3),
                    longitudeDelta: max(0.02, (maxLon - minLon) * 1.3)
                )
            )
        )
    }

    private struct HighlightPin: View {
        let kind: String
        let state: PinState
        let palette: Palette

        var body: some View {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(state == .pending ? Color.white : palette.ash)
                .frame(width: 26, height: 26)
                .background(fill, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                .shadow(radius: 2, y: 1)
                .opacity(state == .skipped ? 0.4 : 1)
        }

        private var fill: Color {
            switch state {
            case .pending: return palette.porphyry
            case .played: return palette.seam
            case .skipped: return palette.seam
            }
        }

        private var symbol: String {
            switch kind {
            case "beach": return "beach.umbrella.fill"
            case "nature": return "mountain.2.fill"
            case "archaeology": return "building.columns.fill"
            case "heritage": return "building.2.fill"
            case "mining": return "hammer.fill"
            case "pass": return "arrow.up.forward"
            case "town": return "house.fill"
            default: return "mappin"
            }
        }
    }
}
