import Foundation
import Combine
import CoreLocation

@MainActor
final class RouteRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var latest: CLLocation?
    @Published private(set) var status = "GPS inactif"
    private(set) var points: [RoutePoint] = []
    private let manager = CLLocationManager()
    private var wantsLocation = false
    private var collecting = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.activityType = .fitness
    }
    func start() {
        latest = nil
        points = []
        wantsLocation = true
        collecting = true
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        refreshAuthorization()
    }
    func restore(points: [RoutePoint]) { self.points = points }
    func pause() { collecting = false; manager.stopUpdatingLocation(); status = "GPS en pause" }
    func resume() { collecting = true; refreshAuthorization() }
    func stop() { wantsLocation = false; collecting = false; manager.stopUpdatingLocation(); status = "GPS inactif" }
    private func refreshAuthorization() {
        guard wantsLocation, collecting else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: status = "Recherche GPS…"; manager.startUpdatingLocation()
        case .denied, .restricted: status = "Localisation non autorisée"
        default: status = "Autoriser la localisation"
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refreshAuthorization() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard self.wantsLocation, self.collecting else { return }
            for location in locations {
                guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 50,
                      abs(location.timestamp.timeIntervalSinceNow) < 30,
                      self.points.last.map({ location.timestamp > $0.date }) ?? true else { continue }
                self.latest = location
                self.status = "GPS ±\(Int(location.horizontalAccuracy)) m"
                self.points.append(RoutePoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, altitude: location.altitude, accuracy: location.horizontalAccuracy, date: location.timestamp))
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.status = "GPS : \(error.localizedDescription)" }
    }
}
