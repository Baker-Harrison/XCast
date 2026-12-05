import XCastKit
import Foundation
import CoreLocation

@MainActor
final class LocationProvider: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuations: [CheckedContinuation<CLLocation?, Never>] = []
    private var timeoutTask: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }

    func requestLocation() async -> CLLocation? {
        await withCheckedContinuation { cont in
            MainThread.next { [weak self] in
                guard let self else { cont.resume(returning: nil); return }
                self.continuations.append(cont)
                switch self.manager.authorizationStatus {
                case .notDetermined:
                    self.scheduleTimeout()
                    self.manager.requestWhenInUseAuthorization()
                case .denied, .restricted:
                    self.finish(nil)
                default:
                    self.scheduleTimeout()
                    self.manager.requestLocation()
                }
            }
        }
    }

    private func scheduleTimeout() {
        timeoutTask?.cancel()
        timeoutTask = MainThread.after(15) { [weak self] in
            guard let self, !self.continuations.isEmpty else { return }
            self.finish(self.manager.location)
        }
    }

    private func finish(_ loc: CLLocation?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let pending = continuations
        continuations.removeAll()
        pending.forEach { $0.resume(returning: loc) }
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
