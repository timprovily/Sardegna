import Foundation
import CoreLocation
import Combine

/// Where you are, and how fast.
///
/// Two modes, because they cost very different amounts of battery. Browsing
/// the route list needs one rough fix to sort routes by distance and to
/// work out sunrise for the theme; driving needs a continuous stream.
///
/// Background updates are on for the drive, which is the other thing a
/// native app gets and a web page never could: the guide keeps working with
/// the phone in your pocket and the screen off.
@MainActor
final class LocationService: NSObject, ObservableObject {

    @Published private(set) var position: GeoPoint?
    @Published private(set) var speedKmh: Double = 0
    @Published private(set) var course: Double = -1
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined
    /// True once we have ever had a fix, so the UI can tell "no permission"
    /// from "permission granted, still waiting".
    @Published private(set) var hasFix = false

    /// Every position update while a drive is running. The engines listen
    /// to this rather than polling the published value.
    let updates = PassthroughSubject<CLLocation, Never>()

    private let manager = CLLocationManager()
    private var tracking = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        authorization = manager.authorizationStatus
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    /// A single fix, for sorting the route list and for sun times. Cheap
    /// enough to ask for whenever the home screen appears.
    func requestOneShot() {
        guard authorization == .authorizedWhenInUse || authorization == .authorizedAlways else { return }
        manager.requestLocation()
    }

    /// The continuous stream a drive needs.
    func startTracking() {
        guard !tracking else { return }
        tracking = true
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        // Keeps the guide talking with the screen off and the phone in a
        // pocket. Paired with the background location entitlement and the
        // blue status bar indicator, which is exactly as it should be:
        // the user can see the app is using their location.
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
    }

    func stopTracking() {
        guard tracking else { return }
        tracking = false
        manager.allowsBackgroundLocationUpdates = false
        manager.stopUpdatingLocation()
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }
}

extension LocationService: CLLocationManagerDelegate {

    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.position = GeoPoint(location.coordinate)
            self.hasFix = true
            // A negative speed means the fix could not measure it; treat
            // that as standing still rather than as a wild number.
            self.speedKmh = location.speed >= 0 ? location.speed * 3.6 : 0
            self.course = location.course
            self.updates.send(location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Log.warn("Location error: \(error.localizedDescription)")
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if self.isAuthorized { self.requestOneShot() }
        }
    }
}
