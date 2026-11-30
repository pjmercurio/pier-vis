import CoreLocation
import Foundation

/// Scripps Pier / La Jolla — used when location access is denied or unavailable.
let scrippsPier = CLLocation(latitude: 32.8669, longitude: -117.2571)

@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()

    private let manager = CLLocationManager()
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Last known position, available instantly.
    var cached: CLLocation? {
        guard let a = UserDefaults.standard.array(forKey: "lastLocation") as? [Double], a.count == 2 else { return nil }
        return CLLocation(latitude: a[0], longitude: a[1])
    }

    /// A fresh fix (or the cached one if Location Services is unavailable). Concurrent
    /// callers share the same request.
    func currentLocation() async -> CLLocation? {
        switch manager.authorizationStatus {
        case .denied, .restricted: return cached
        default: break
        }
        let loc: CLLocation? = await withCheckedContinuation { cont in
            waiters.append(cont)
            guard waiters.count == 1 else { return }
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                manager.requestLocation()
            }
            // Don't hang forever if Location Services never answers.
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.finish(nil) }
        }
        return loc ?? cached
    }

    private func finish(_ loc: CLLocation?) {
        if let loc {
            UserDefaults.standard.set([loc.coordinate.latitude, loc.coordinate.longitude], forKey: "lastLocation")
        }
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: loc) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard !self.waiters.isEmpty else { return }
            switch status {
            case .authorizedAlways, .authorized: self.manager.requestLocation()
            case .denied, .restricted: self.finish(nil)
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in self.finish(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
