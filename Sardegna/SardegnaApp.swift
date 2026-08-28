import SwiftUI

@main
struct SardegnaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .sardegnaEnvironment(model)
                // The app carries its own light/dark setting, which on
                // automatic follows the real sun at your location rather
                // than the phone's appearance switch.
                .preferredColorScheme(model.resolvedScheme)
                .tint(model.palette.sea)
        }
    }
}

/// Puts the model and each service a view might watch into the
/// environment.
///
/// Handing down only `AppModel` would look tidier, but SwiftUI redraws on
/// the object a view actually declares — so a screen watching only the
/// model would miss a new GPS fix or a finished import, because those
/// publish from the services rather than from the model. Injecting them
/// individually lets each screen say exactly what it depends on, and be
/// redrawn for that and nothing else.
extension View {
    func sardegnaEnvironment(_ model: AppModel) -> some View {
        self
            .environmentObject(model)
            .environmentObject(model.settings)
            .environmentObject(model.routes)
            .environmentObject(model.location)
            .environmentObject(model.speech)
            .environmentObject(model.tour)
            .environmentObject(model.navigation)
            .environmentObject(model.stories)
            .environmentObject(model.regionFacts)
            .environmentObject(model.storyWriter)
            .environmentObject(model.importer)
            .environmentObject(model.routeBuilder)
            .environmentObject(model.intelligence)
            .environmentObject(model.cycleNodes)
            .environmentObject(model.cloud)
            .environmentObject(model.publishers)
            .environmentObject(model.edits)
            .environment(\.palette, model.palette)
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            HomeView()
        }
        .fullScreenCover(item: Binding(
            get: { model.activeRoute.map(ActiveDrive.init) },
            set: { if $0 == nil { model.endDrive() } }
        )) { drive in
            DriveView(route: drive.route)
                .sardegnaEnvironment(model)
        }
        .onChange(of: scenePhase) { _, phase in
            // A voice downloaded in iOS Settings while the app was in the
            // background is picked up the moment we come back to the
            // front — no relaunch needed, unlike the web version.
            if phase == .active { model.refreshTheme() }
        }
    }
}

/// A tiny wrapper so `fullScreenCover(item:)` has something Identifiable to
/// hold onto.
struct ActiveDrive: Identifiable {
    let route: Route
    var id: String { route.id }
    init(_ route: Route) { self.route = route }
}
