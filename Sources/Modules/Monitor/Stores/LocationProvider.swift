import Foundation
import CoreLocation

/// One-shot location lookups for weather.
/// State is only touched on the main thread (requests hop there first), hence @unchecked.
@MainActor
final class LocationProvider: NSObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = LocationProvider()
    private let manager = CLLocationManager()
    private var continuations: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }

    func requestLocation() async -> CLLocation? {
        await withCheckedContinuation { cont in
            DispatchQueue.main.async {
                self.continuations.append(cont)
                switch self.manager.authorizationStatus {
                case .notDetermined: self.manager.requestWhenInUseAuthorization()
                case .denied, .restricted: self.finish(nil)
                default: self.manager.requestLocation()
                }
            }
        }
    }

    private func finish(_ loc: CLLocation?) {
        let c = continuations
        continuations.removeAll()
        c.forEach { $0.resume(returning: loc) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard !continuations.isEmpty else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .denied, .restricted: finish(nil)
        default: manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(manager.location)
    }

    func placeName(for location: CLLocation) async -> (String, String)? {
        guard let p = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        return (p.locality ?? p.name ?? "Current Location", p.administrativeArea ?? p.country ?? "")
    }
}
