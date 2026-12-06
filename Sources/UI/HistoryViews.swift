import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var archive: LocalStore
    private let days = 7
    private func records(lastDays: Int) -> [SwimRecord] {
        let start = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: -(lastDays - 1), to: Date())!)
        return archive.records.filter { $0.date >= start }
    }
    private var selected: [SwimRecord] { records(lastDays: days) }
    private func kilometers(_ list: [SwimRecord]) -> String {
        String(format: "%.1f km", list.reduce(0) { $0 + ($1.meters ?? 0) } / 1000).replacingOccurrences(of: ".", with: ",")
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Eyebrow(title: "7 derniers jours")
                    MetricNumber(value: "\(SwimFormat.meters(selected.reduce(0) { $0 + ($1.meters ?? 0) })) m", color: SwimTheme.accent(archive.settings.accent), size: 35)
                }.frame(maxWidth: .infinity, alignment: .leading)
                ValueRow(title: "Séances", value: "\(selected.count)")
                ValueRow(title: "Durée", value: SwimFormat.time(selected.reduce(0) { $0 + $1.duration }))
                weekBars
                if let longest = selected.max(by: { ($0.meters ?? 0) < ($1.meters ?? 0) }) {
                    ValueRow(title: "Plus longue séance", value: "\(SwimFormat.meters(longest.meters)) m", color: SwimTheme.cyan)
                }
                Divider()
                ValueRow(title: "30 derniers jours", value: kilometers(records(lastDays: 30)))
                ValueRow(title: "12 derniers mois", value: kilometers(records(lastDays: 365)))
                NavigationLink("Voir l’historique") { HistoryView() }
                Text("Séances SwimUltra enregistrées sur cette montre. Les distances saisies des drills sont incluses.").font(.caption2).foregroundStyle(.secondary)
            }.padding(.horizontal, 5)
        }.navigationTitle("Dashboard")
    }
    private var weekBars: some View {
        let calendar = Calendar.current
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: Date()) }
        let distances = dates.map { day in archive.records.filter { calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + ($1.meters ?? 0) } }
        let maximum = max(1, distances.max() ?? 1)
        return VStack(alignment: .leading, spacing: 5) {
            Eyebrow(title: "Les 7 derniers jours")
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(dates.enumerated()), id: \.offset) { i, day in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3).fill(i == 6 ? SwimTheme.accent(archive.settings.accent) : .white.opacity(0.28)).frame(height: max(2, 50 * distances[i] / maximum))
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.system(size: 9)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)) : \(Int(distances[i])) mètres")
                }
            }.frame(height: 65, alignment: .bottom)
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject private var archive: LocalStore
    @EnvironmentObject private var workout: WorkoutManager
    @State private var pendingDeletion: SwimRecord?
    var body: some View {
        List {
            if archive.records.isEmpty {
                VStack(spacing: 9) { Image(systemName: "figure.pool.swim").font(.largeTitle); Text("Ta première séance apparaîtra ici.").font(.caption).multilineTextAlignment(.center) }.padding(.vertical, 15)
            }
            ForEach(archive.records) { record in
                NavigationLink { RecordDetailView(record: record) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.date.formatted(.dateTime.day().month(.abbreviated))).font(.system(size: 11)).foregroundStyle(.secondary)
                        Text("\(SwimFormat.meters(record.meters)) m").font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(SwimTheme.lime)
                        Text("\(record.cold == true ? "Froid · " : "")\(record.mode.shortTitle) · \(SwimFormat.time(record.duration))").font(.system(size: 11))
                        if !record.healthSaved { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange).accessibilityLabel("Enregistrement Santé non confirmé") }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { pendingDeletion = record } label: { Label("Supprimer", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Historique")
        .confirmationDialog("Supprimer cette séance ?", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible, presenting: pendingDeletion) { record in
            Button("Supprimer de SwimUltra", role: .destructive) { Task { await workout.deleteRecord(record, fromHealth: false) } }
            if record.healthKitID != nil {
                Button("Supprimer aussi de Santé", role: .destructive) { Task { await workout.deleteRecord(record, fromHealth: true) } }
            }
            Button("Annuler", role: .cancel) {}
        } message: { record in
            Text("\(SwimFormat.meters(record.meters)) m · \(record.date.formatted(.dateTime.day().month(.abbreviated))). Suppression définitive.")
        }
    }
}

struct SummaryView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    var record: SwimRecord
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle").font(.system(size: 30)).foregroundStyle(SwimTheme.lime)
                RecordMetrics(record: record)
                if let error = archive.errorMessage {
                    Text(error).font(.caption2).foregroundStyle(.orange)
                    Button("Réessayer la sauvegarde") { workout.persistSummary() }
                }
                NavigationLink("Détail de la séance") { RecordDetailView(record: record) }
                CapsuleAction(title: "Terminé", systemImage: "checkmark") { workout.dismissSummary() }.disabled(archive.errorMessage != nil)
            }.padding(.horizontal, 5)
        }.navigationTitle("Résumé").navigationBarBackButtonHidden()
    }
}

struct RecordMetrics: View {
    var record: SwimRecord
    var body: some View {
        VStack(spacing: 1) {
            MetricNumber(value: "\(SwimFormat.meters(record.meters)) m", color: SwimTheme.lime, size: 36)
            Text(record.mode.title).font(.system(size: 11)).foregroundStyle(.secondary)
            ValueRow(title: "Durée séance", value: SwimFormat.time(record.duration), color: SwimTheme.lime)
            ValueRow(title: "FC moy. / max.", value: "\(SwimFormat.number(record.meanHeartRate)) / \(SwimFormat.number(record.maxHeartRate))", color: SwimTheme.pink)
            ValueRow(title: "Énergie active", value: "\(SwimFormat.number(record.energy)) kcal")
            ValueRow(title: "Mouvements", value: SwimFormat.number(record.strokeCount))
            if let effort = record.effort { ValueRow(title: "Effort", value: "\(effort)/10 · \(EffortScale.label(effort))", color: SwimTheme.orange) }
            if let error = record.effortSaveError { Text("Effort non transmis à Santé : \(error)").font(.caption2).foregroundStyle(.orange) }
            if let minTemp = record.temperatures.map(\.celsius).min() { ValueRow(title: "Eau min. mesurée", value: String(format: "%.1f °C", minTemp), color: SwimTheme.cyan) }
            if record.correctedMeters != nil {
                ValueRow(title: "Distance Santé", value: "\(SwimFormat.meters(record.measuredMeters)) m")
                Text("Total SwimUltra corrigé avec les distances drill saisies. Santé conserve sa mesure.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text(record.healthSaved ? "Enregistrée dans Santé" : "Santé : enregistrement non confirmé").font(.system(size: 10)).foregroundStyle(record.healthSaved ? .green : .orange).padding(.top, 5)
            if let error = record.healthSaveError { Text(error).font(.caption2).foregroundStyle(.orange) }
            if let error = record.routeSaveError { Text(error).font(.caption2).foregroundStyle(.orange) }
        }
    }
}

struct RecordDetailView: View {
    var record: SwimRecord
    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                if let planName = record.planName { Text(planName).font(.headline) }
                RecordMetrics(record: record)
                if !record.splits.isEmpty {
                    Divider()
                    Eyebrow(title: "Exercices et répétitions")
                    ForEach(Array(record.splits.enumerated()), id: \.element.id) { i, split in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(i + 1). \(split.title)").font(.system(size: 11, weight: .semibold)).foregroundStyle(split.kind == .drill ? SwimTheme.purple : .white)
                            ValueRow(title: "\(SwimFormat.meters(split.meters)) m", value: SwimFormat.time(split.seconds), color: SwimTheme.lime)
                            if let swim = split.swimSeconds, split.kind == .swim {
                                Text("Nage \(SwimFormat.time(swim)) · repos \(SwimFormat.time(split.restSeconds ?? 0))\(split.lengths.map { $0 > 0 ? " · \($0) long." : "" } ?? "")\(split.stroke.map { " · \($0)" } ?? "")").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            if let pace = split.pace { Text("\(SwimFormat.pace(pace)) /100 m \(split.paceIsDetected ? "en nage" : "estimé")").font(.system(size: 10)).foregroundStyle(SwimTheme.cyan) }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(7).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }
                    Text("Allure calculée sur le temps de nage détecté (longueurs), repos exclus. Distances sujettes à la latence des mesures. Drills exclus de l’allure.").font(.caption2).foregroundStyle(.secondary)
                }
                if record.route.count > 1 { RouteSketch(points: record.route).frame(height: 120); Text("Tracé GPS · sans fond de carte").font(.caption2).foregroundStyle(.secondary) }
            }.padding(.horizontal, 5)
        }.navigationTitle(record.date.formatted(.dateTime.day().month(.abbreviated)))
    }
}

struct RouteSketch: View {
    var points: [RoutePoint]
    var body: some View {
        Canvas { context, size in
            guard let first = points.first, points.count > 1 else { return }
            let cosine = cos(first.latitude * .pi / 180)
            let xs = points.map { ($0.longitude - first.longitude) * cosine }
            let ys = points.map { $0.latitude - first.latitude }
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0, minY = ys.min() ?? 0, maxY = ys.max() ?? 0
            let scale = min((size.width - 16) / max(0.000001, maxX - minX), (size.height - 16) / max(0.000001, maxY - minY))
            let ox = (size.width - (maxX - minX) * scale) / 2
            let oy = (size.height - (maxY - minY) * scale) / 2
            var path = Path()
            for i in points.indices {
                let p = CGPoint(x: ox + (xs[i] - minX) * scale, y: size.height - oy - (ys[i] - minY) * scale)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            context.stroke(path, with: .color(SwimTheme.cyan), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }.background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }
}
