import Foundation
import Combine
import CoreMotion

@MainActor
final class WaterSensor: NSObject, ObservableObject, CMWaterSubmersionManagerDelegate {
    @Published private(set) var latest: TemperatureSample?
    @Published private(set) var submerged = false
    @Published private(set) var status = "En attente d’immersion"
    private(set) var samples: [TemperatureSample] = []
    private var sensor: CMWaterSubmersionManager?

    func start(enabled: Bool) {
        stop()
        samples = []
        latest = nil
        guard enabled else { status = "Capteur désactivé"; return }
        guard CMWaterSubmersionManager.waterSubmersionAvailable else {
            status = "Capteur indisponible sur cet appareil"
            return
        }
        status = "En attente d’immersion"
        let manager = CMWaterSubmersionManager()
        sensor = manager
        manager.delegate = self
    }
    func restore(samples: [TemperatureSample]) { self.samples = samples; latest = samples.last }
    func stop() { sensor?.delegate = nil; sensor = nil; submerged = false }
    func current(at date: Date = Date()) -> TemperatureSample? {
        guard submerged, let latest, date.timeIntervalSince(latest.date) <= 120 else { return nil }
        return latest
    }
    nonisolated func manager(_ manager: CMWaterSubmersionManager, didUpdate event: CMWaterSubmersionEvent) {
        let isSubmerged = event.state == .submerged
        Task { @MainActor in
            guard self.sensor === manager else { return }
            self.submerged = isSubmerged
            self.status = isSubmerged ? "Mesure dans l’eau" : "En attente d’immersion"
        }
    }
    nonisolated func manager(_ manager: CMWaterSubmersionManager, didUpdate measurement: CMWaterSubmersionMeasurement) {
        // Depth is deliberately not presented as a dive instrument.
    }
    nonisolated func manager(_ manager: CMWaterSubmersionManager, didUpdate measurement: CMWaterTemperature) {
        let uncertainty = measurement.temperatureUncertainty
        let deltaCelsius = uncertainty.converted(to: .celsius).value - Measurement(value: 0, unit: uncertainty.unit).converted(to: .celsius).value
        let sample = TemperatureSample(celsius: measurement.temperature.converted(to: .celsius).value, uncertainty: abs(deltaCelsius), date: measurement.date)
        Task { @MainActor in
            guard self.sensor === manager, sample.celsius.isFinite, sample.uncertainty.isFinite else { return }
            self.latest = sample
            self.samples.append(sample)
        }
    }
    nonisolated func manager(_ manager: CMWaterSubmersionManager, errorOccurred error: Error) {
        Task { @MainActor in
            guard self.sensor === manager else { return }
            self.submerged = false
            self.status = "Capteur : \(error.localizedDescription)"
        }
    }
}
