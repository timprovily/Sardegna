import SwiftUI
import MapKit
import UIKit

/// The map you drive on, as opposed to `RouteMap`, which is the map you
/// plan on. They pull in opposite directions and that is why they are two
/// views rather than one with a flag.
///
/// A planning map wants north up, the whole route in frame, and to sit
/// still while you read it. A driving map wants the road ahead filling the
/// screen, the direction you are travelling pointing up, and to move under
/// you without ever being touched. Every choice below follows from the
/// second of those.
struct DriveMap: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var tour: TourEngine
    @EnvironmentObject private var navigation: NavigationEngine
    @Environment(\.palette) private var palette

    let route: Route

    @State private var camera: MapCameraPosition = .automatic
    /// The last direction we trusted. A stationary GPS reports its course
    /// as -1, and at walking pace it wanders wildly — snapping the map to
    /// that would spin the world around a parked car.
    @State private var heading: Double = 0
    @State private var framedOnce = false

    var body: some View {
        Map(position: $camera) {
            let coordinates = navigation.geometry.points.map(\.coordinate)
            if coordinates.count > 1 {
                // A casing under the line, the way every road map draws a
                // road: the dark edge is what separates it from a green
                // hillside or a grey town at a glance.
                MapPolyline(coordinates: coordinates)
                    .stroke(palette.ink.opacity(0.55),
                            style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: coordinates)
                    .stroke(palette.sea,
                            style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            }

            ForEach(remainingHighlights) { highlight in
                Annotation(highlight.name[model.language], coordinate: highlight.coordinate, anchor: .bottom) {
                    DrivePin(
                        symbol: symbol(for: highlight.kind),
                        isNext: highlight.id == tour.nextHighlight?.id,
                        palette: palette
                    )
                }
                .annotationTitles(.hidden)
            }

            if let finish = route.finish {
                Marker("", systemImage: "flag.checkered", coordinate: finish.coordinate)
                    .tint(palette.porphyry)
            }

            UserAnnotation()
        }
        // `.realistic` is what makes the tilt worth having: terrain rises
        // and buildings stand up, so a bend in the Supramonte looks like a
        // bend in the Supramonte. Traffic is on because you are in it.
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll, showsTraffic: true))
        .mapControlVisibility(.hidden)
        .overlay(alignment: .bottomTrailing) { controls }
        .onAppear { follow(force: true) }
        .onChange(of: location.position) { _, _ in follow() }
        .onChange(of: settings.map3D) { _, _ in follow(force: true) }
    }

    // ── The camera ────────────────────────────────────────────────────

    /// Places the camera behind and above you, looking up the road.
    ///
    /// Two numbers do the work, and both scale with speed, because what you
    /// need to see is not a distance but an amount of *time* ahead — the
    /// same principle the travel modes are built on. At a standstill you
    /// want the junction under your wheels; at ninety you want the next
    /// half kilometre.
    private func follow(force: Bool = false) {
        guard let position = location.position else {
            if !framedOnce { frameWholeRoute() }
            return
        }
        // Once you have dragged the map, it stays where you put it until
        // you ask for it back. Nothing is more irritating than a map that
        // snaps home while you are looking at something.
        guard force || !camera.positionedByUser else { return }

        framedOnce = true
        let metresPerSecond = max(0, location.speedKmh / 3.6)

        if location.course >= 0, location.speedKmh > 3 {
            heading = location.course
        }

        guard settings.map3D else {
            // Flat, but still heading-up: north-up while driving means
            // reading the map upside down half the time.
            let span = 260 + metresPerSecond * 18
            withAnimation(.linear(duration: 1.0)) {
                camera = .camera(
                    MapCamera(
                        centerCoordinate: Geo.destination(
                            from: position, bearingDegrees: heading, metres: span * 0.12
                        ).coordinate,
                        distance: span * 3.2,
                        heading: heading,
                        pitch: 0
                    )
                )
            }
            return
        }

        // Push the centre point a little way up the road, so you sit below
        // the middle of the map and most of it shows where you are going.
        //
        // "A little way" is the correction: this used to shove the centre
        // far enough ahead that your own position left the map area
        // entirely and hid under the story card. The map has its own bounds
        // now, and the shift only has to move you off dead centre.
        let lookAhead = 45 + metresPerSecond * 4
        let centre = Geo.destination(from: position, bearingDegrees: heading, metres: lookAhead)

        withAnimation(.linear(duration: 1.0)) {
            camera = .camera(
                MapCamera(
                    centerCoordinate: centre.coordinate,
                    distance: 420 + metresPerSecond * 20,
                    heading: heading,
                    // Steep enough to read as perspective, shallow enough
                    // that the road does not vanish into the horizon.
                    pitch: 62
                )
            )
        }
    }

    private func frameWholeRoute() {
        let points = navigation.geometry.points.isEmpty ? route.skeleton : navigation.geometry.points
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

    // ── Controls ──────────────────────────────────────────────────────

    private var controls: some View {
        VStack(spacing: 12) {
            if camera.positionedByUser {
                mapButton("location.fill", model.string(.driveRecenter)) {
                    follow(force: true)
                }
            }
            mapButton(
                settings.map3D
                    ? Self.symbol("view.2d", or: "map.fill")
                    : Self.symbol("view.3d", or: "cube.fill"),
                settings.map3D ? model.string(.driveTwoD) : model.string(.driveThreeD)
            ) {
                settings.map3D.toggle()
            }
        }
        .padding(.trailing, 14)
        .padding(.bottom, 14)
    }

    /// SF Symbols come and go between OS versions, and a name that does not
    /// exist renders as nothing at all rather than failing the build — a
    /// blank button you would only find by looking. So the preferred name
    /// is checked once and quietly swapped for one that has been in the set
    /// since the beginning.
    private static func symbol(_ preferred: String, or fallback: String) -> String {
        UIImage(systemName: preferred) != nil ? preferred : fallback
    }

    private func mapButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(palette.quartz)
                // 58pt, well past Apple's 44pt minimum. This is aimed at
                // arm's length, one-handed, without looking down for long
                // — the old 46pt target was demonstrably too small.
                .frame(width: 58, height: 58)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(palette.seam.opacity(0.5), lineWidth: 1))
                // Without this the tappable area is the glyph, not the
                // circle drawn around it.
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // ── Pins ──────────────────────────────────────────────────────────

    /// Places already told are dropped rather than greyed out. On a tilted
    /// map they would sit behind you, stacked on the horizon, adding
    /// clutter to the one part of the screen that matters least.
    private var remainingHighlights: [Highlight] {
        route.highlights.filter {
            !tour.playedIDs.contains($0.id) && !tour.skippedIDs.contains($0.id)
        }
    }

    private func symbol(for kind: String) -> String {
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

    private struct DrivePin: View {
        let symbol: String
        let isNext: Bool
        let palette: Palette

        var body: some View {
            Image(systemName: symbol)
                .font(.system(size: isNext ? 14 : 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: isNext ? 32 : 24, height: isNext ? 32 : 24)
                .background(isNext ? palette.porphyry : palette.seam, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                .shadow(radius: 3, y: 1)
        }
    }
}
