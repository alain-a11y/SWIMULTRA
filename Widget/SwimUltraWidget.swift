import WidgetKit
import SwiftUI

/// Complication « kilométrage de la semaine ». Lit le cumul publié par l'app dans l'App Group ;
/// un appui ouvre l'écran Semaine de l'app (swimultra://weekly).
@main
struct SwimUltraWidgetBundle: WidgetBundle {
    var body: some Widget { WeeklyDistanceWidget() }
}

struct WeeklyEntry: TimelineEntry {
    let date: Date
    let snapshot: WeeklySnapshot
}

struct WeeklyProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeeklyEntry {
        WeeklyEntry(date: Date(), snapshot: WeeklySnapshot(weekStart: WeeklyStats.currentWeekStart(), meters: 12_400, sessions: 4, updatedAt: Date()))
    }
    func getSnapshot(in context: Context, completion: @escaping (WeeklyEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : WeeklyEntry(date: Date(), snapshot: WeeklyStats.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyEntry>) -> Void) {
        let now = Date()
        let current = WeeklyEntry(date: now, snapshot: WeeklyStats.load(now: now))
        // Remise à zéro automatique lundi 00:00, même si l'app n'est pas relancée.
        let nextWeek = WeeklyStats.nextWeekStart(now)
        let reset = WeeklyEntry(date: nextWeek, snapshot: WeeklySnapshot(weekStart: nextWeek, meters: 0, sessions: 0, updatedAt: now))
        completion(Timeline(entries: [current, reset], policy: .after(nextWeek)))
    }
}

struct WeeklyDistanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WeeklyStats.widgetKind, provider: WeeklyProvider()) { entry in
            WeeklyDistanceView(entry: entry)
                .widgetURL(WeeklyStats.weeklyURL)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Km de la semaine")
        .description("Distance nagée depuis lundi. Appuie pour voir le détail et démarrer une séance.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct WeeklyDistanceView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeeklyEntry
    private var km: String { entry.snapshot.kilometersText }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: -2) {
                    Text(km).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    Text("km").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                }
            }
        case .accessoryCorner:
            Text(km).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.6)
                .widgetLabel { Label("km cette semaine", systemImage: "figure.pool.swim") }
        case .accessoryInline:
            Label("\(km) km · \(entry.snapshot.sessions) séance\(entry.snapshot.sessions > 1 ? "s" : "")", systemImage: "figure.pool.swim")
        default:
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "figure.pool.swim").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Cette semaine").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(km).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("km").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    }
                    Text("\(entry.snapshot.sessions) séance\(entry.snapshot.sessions > 1 ? "s" : "")").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}
