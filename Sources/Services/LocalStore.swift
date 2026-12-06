import Foundation
import Combine
import WidgetKit

@MainActor
final class LocalStore: ObservableObject {
    static let shared = LocalStore()
    @Published var settings: SwimSettings { didSet { persistSettings() } }
    @Published private(set) var records: [SwimRecord] = []
    @Published private(set) var plans: [SwimPlan] = []
    @Published var errorMessage: String?
    @Published private(set) var weekly: WeeklySnapshot = .empty
    let directory: URL

    private init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SwimUltra", isDirectory: true)
        settings = (UserDefaults.standard.data(forKey: "swimSettings").flatMap { try? JSONDecoder().decode(SwimSettings.self, from: $0) }) ?? SwimSettings()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            records = try load("sessions.json", fallback: [])
            plans = try load("plans.json", fallback: SwimPlan.examples)
        } catch { errorMessage = "Lecture des données : \(error.localizedDescription)" }
        weekly = WeeklyStats.snapshot(from: records)
        // Pas d'appel WidgetKit dans l'init : refreshWeekly() est déclenché au premier passage au premier plan.
    }
    /// Recalcule le cumul hebdo, le publie dans l'App Group et rafraîchit la complication.
    /// À appeler après chaque sauvegarde et au retour au premier plan (changement de semaine).
    func refreshWeekly() {
        let snapshot = WeeklyStats.snapshot(from: records)
        let shared = WeeklyStats.load()
        let unchanged = { (a: WeeklySnapshot, b: WeeklySnapshot) in a.weekStart == b.weekStart && a.meters == b.meters && a.sessions == b.sessions }
        guard !(unchanged(snapshot, weekly) && unchanged(snapshot, shared)) else { return }
        weekly = snapshot
        WeeklyStats.store(snapshot)
        Task.detached(priority: .utility) { WidgetCenter.shared.reloadTimelines(ofKind: WeeklyStats.widgetKind) }
    }
    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "swimSettings") }
    }
    func load<T: Decodable>(_ name: String, fallback: T) throws -> T {
        let url = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return fallback }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
    func write<T: Encodable>(_ value: T, name: String) throws {
        let data = try JSONEncoder().encode(value)
        let url = directory.appendingPathComponent(name)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try mutableURL.setResourceValues(values)
    }
    func save(_ record: SwimRecord) throws {
        var updated = records.filter { $0.id != record.id }
        updated.append(record)
        updated.sort { $0.date > $1.date }
        try write(updated, name: "sessions.json")
        records = updated
        errorMessage = nil
        refreshWeekly()
    }
    func deleteRecord(_ id: UUID) {
        let updated = records.filter { $0.id != id }
        do { try write(updated, name: "sessions.json"); records = updated; refreshWeekly() }
        catch { errorMessage = "Suppression de la séance : \(error.localizedDescription)" }
    }
    func savePlan(_ plan: SwimPlan) {
        var updated = plans.filter { $0.id != plan.id }
        updated.append(plan)
        do { try write(updated, name: "plans.json"); plans = updated }
        catch { errorMessage = "Enregistrement du programme : \(error.localizedDescription)" }
    }
    func deletePlan(_ id: UUID) {
        let updated = plans.filter { $0.id != id }
        do { try write(updated, name: "plans.json"); plans = updated }
        catch { errorMessage = error.localizedDescription }
    }
    func removeCheckpoint() {
        let url = directory.appendingPathComponent("active.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.removeItem(at: url) }
            catch { errorMessage = "Nettoyage de la séance : \(error.localizedDescription)" }
        }
    }
}
