import Foundation

/// Kilométrage de la semaine en cours (lundi → dimanche), partagé avec la complication
/// via l'App Group. Foundation uniquement : ce fichier est compilé par l'app, le widget et le package SPM.
struct WeeklySnapshot: Codable, Equatable {
    /// Début de la semaine (lundi 00:00) à laquelle ce cumul appartient.
    var weekStart: Date
    var meters: Double
    var sessions: Int
    var updatedAt: Date

    static let empty = WeeklySnapshot(weekStart: WeeklyStats.currentWeekStart(), meters: 0, sessions: 0, updatedAt: .distantPast)

    var kilometersText: String {
        let km = meters / 1000
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.minimumFractionDigits = km < 10 ? 1 : 0
        formatter.maximumFractionDigits = km < 10 ? 1 : 0
        return formatter.string(from: km as NSNumber) ?? "0"
    }
}

enum WeeklyStats {
    /// Identifiant de l'App Group — doit exister dans les deux fichiers .entitlements et sur le portail développeur.
    static let appGroup = "group.sport.ultra"
    static let snapshotKey = "weeklySnapshot"
    static let widgetKind = "SwimUltraWeekly"
    /// Ouvert par la complication ; géré dans SwimUltraApp.onOpenURL.
    static let weeklyURL = URL(string: "swimultra://weekly")!

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.locale = Locale(identifier: "fr_FR")
        calendar.firstWeekday = 2
        return calendar
    }

    static func currentWeekStart(_ date: Date = Date()) -> Date {
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    static func nextWeekStart(_ date: Date = Date()) -> Date {
        calendar.date(byAdding: .weekOfYear, value: 1, to: currentWeekStart(date)) ?? date.addingTimeInterval(7 * 86_400)
    }

    /// Cumule les séances de la semaine en cours. Les séances sans distance comptent pour 0 m mais sont comptées.
    static func snapshot(from records: [SwimRecord], now: Date = Date()) -> WeeklySnapshot {
        let start = currentWeekStart(now)
        let end = nextWeekStart(now)
        let week = records.filter { $0.date >= start && $0.date < end }
        return WeeklySnapshot(weekStart: start, meters: week.reduce(0) { $0 + ($1.meters ?? 0) }, sessions: week.count, updatedAt: now)
    }

    static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func store(_ snapshot: WeeklySnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        sharedDefaults?.set(data, forKey: snapshotKey)
    }

    /// Relit le cumul partagé ; renvoie une semaine vide si le cumul stocké appartient à une semaine passée.
    static func load(now: Date = Date()) -> WeeklySnapshot {
        guard let data = sharedDefaults?.data(forKey: snapshotKey),
              let snapshot = try? JSONDecoder().decode(WeeklySnapshot.self, from: data) else { return .empty }
        return snapshot.weekStart == currentWeekStart(now) ? snapshot : WeeklySnapshot(weekStart: currentWeekStart(now), meters: 0, sessions: 0, updatedAt: snapshot.updatedAt)
    }
}
