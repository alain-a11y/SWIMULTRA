import SwiftUI

struct RootView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    @EnvironmentObject private var router: AppRouter
    var body: some View {
        ZStack {
            SwimTheme.background(archive.settings.background).ignoresSafeArea()
            switch workout.status {
            case .idle:
                // Pages verticales (couronne / balayage) : rien ne défile à l'intérieur d'une page.
                // Un seul NavigationStack autour du TabView : plusieurs stacks dans des pages
                // verticales font planter la barre de navigation watchOS (« Layout requested for visible navigation bar »).
                NavigationStack {
                    TabView(selection: $router.page) {
                        HomeView().tag(AppPage.home)
                        SessionsPageView().tag(AppPage.sessions)
                        WeeklyView().tag(AppPage.weekly)
                        MorePageView().tag(AppPage.more)
                    }
                    .tabViewStyle(.verticalPage)
                }
            case .preparing, .countdown, .starting:
                VStack(spacing: 10) {
                    Eyebrow(title: workout.status == .countdown ? "Départ" : "Préparation")
                    if workout.status == .countdown { MetricNumber(value: "\(workout.countdown)", color: SwimTheme.accent(archive.settings.accent), size: 100) }
                    else { ProgressView(); Text("Autorisation et capteurs").font(.caption2).foregroundStyle(.secondary) }
                    if workout.status != .starting { Button("Annuler", role: .cancel) { workout.cancelStart() } }
                }
            case .running, .paused:
                LiveWorkoutView()
            case .finishing:
                VStack(spacing: 12) { ProgressView(); Text("Enregistrement…").font(.headline) }
            case .summary:
                if let record = workout.summary { NavigationStack { SummaryView(record: record) } }
            }
        }
        .alert("SwimUltra", isPresented: Binding(get: { workout.message != nil }, set: { if !$0 { workout.message = nil } })) {
            Button("OK") { workout.message = nil }
        } message: { Text(workout.message ?? "") }
    }
}


/// Page 1 — quatre départs en grille. Un appui lance la séance (Eau froide : choix du lieu et du rappel).
struct HomeView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    private var accent: Color { SwimTheme.accent(archive.settings.accent) }
    var body: some View {
        VStack(spacing: 6) {
            PageHeader(title: "Nouvelle séance", color: accent)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    startTile(title: "Bassin", badge: "25", color: accent, highlighted: archive.settings.defaultMode == .pool25) { Task { await workout.start(mode: .pool25) } }
                    startTile(title: "Bassin", badge: "50", color: accent, highlighted: archive.settings.defaultMode == .pool50) { Task { await workout.start(mode: .pool50) } }
                }
                GridRow {
                    startTile(title: "Eau libre", symbol: "water.waves", color: SwimTheme.cyan) { Task { await workout.start(mode: .openWater) } }
                    NavigationLink { ColdStartView() } label: { tileLabel(title: "Eau froide", badge: nil, symbol: "snowflake", color: .white, highlighted: false) }
                        .buttonStyle(.plain).accessibilityLabel("Séance eau froide")
                }
            }
            if let error = archive.errorMessage { Text(error).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(.horizontal, 2)
        .containerBackground(SwimTheme.background(archive.settings.background), for: .navigation)
    }
    private func startTile(title: String, badge: String? = nil, symbol: String? = nil, color: Color, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { tileLabel(title: title, badge: badge, symbol: symbol, color: color, highlighted: highlighted) }
            .buttonStyle(.plain).accessibilityLabel("Démarrer \(title) \(badge ?? "")")
    }
}

/// Tuile carrée de départ, partagée par l'accueil et l'écran eau froide.
@ViewBuilder
func tileLabel(title: String, badge: String?, symbol: String?, color: Color, highlighted: Bool) -> some View {
    VStack(spacing: 5) {
        ZStack {
            Circle().fill(color).frame(width: 46, height: 46)
            if let badge { Text(badge).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.black) }
            else if let symbol { Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.black) }
        }
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 6)
    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).stroke(highlighted ? color : .clear, lineWidth: 1.5))
}

/// Eau froide : lieu (bassin 25/50 ou eau libre) et rappel de durée, puis départ.
struct ColdStartView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    var body: some View {
        VStack(spacing: 6) {
            IntegerAdjustment(title: "Rappel", value: $archive.settings.coldReminderMinutes, range: 0...180, step: 1, suffix: " min")
            HStack(spacing: 6) {
                Button { Task { await workout.start(mode: .pool25, cold: true) } } label: { tileLabel(title: "25 m", badge: "25", symbol: nil, color: SwimTheme.cyan, highlighted: false) }.buttonStyle(.plain)
                Button { Task { await workout.start(mode: .pool50, cold: true) } } label: { tileLabel(title: "50 m", badge: "50", symbol: nil, color: SwimTheme.cyan, highlighted: false) }.buttonStyle(.plain)
                Button { Task { await workout.start(mode: .openWater, cold: true) } } label: { tileLabel(title: "Libre", badge: nil, symbol: "water.waves", color: SwimTheme.cyan, highlighted: false) }.buttonStyle(.plain)
            }
            Text(archive.settings.coldReminderMinutes == 0 ? "Sans rappel. Température affichée en 2e page." : "Vibration à \(archive.settings.coldReminderMinutes) min. Ce n’est pas une durée sûre.").font(.system(size: 9)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 2)
        .navigationTitle("Eau froide")
        .containerBackground(SwimTheme.background(archive.settings.background), for: .navigation)
    }
}

/// Page 2 — programmes et entraînements, rappel de durée pour toutes les séances.
struct SessionsPageView: View {
    @EnvironmentObject private var archive: LocalStore
    private var accent: Color { SwimTheme.accent(archive.settings.accent) }
    var body: some View {
        VStack(spacing: 6) {
            PageHeader(title: "Séances", color: accent)
            HStack(spacing: 6) {
                NavigationLink { PlanEditorView(plan: SwimPlan()) } label: { tileLabel(title: "Prog. rapide", badge: nil, symbol: "slider.horizontal.3", color: accent, highlighted: false) }.buttonStyle(.plain)
                NavigationLink { PlansView() } label: { tileLabel(title: "Entraînements", badge: nil, symbol: "list.bullet.rectangle", color: .white, highlighted: false) }.buttonStyle(.plain)
            }
            Toggle(isOn: $archive.settings.coldReminderEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Rappel de durée").font(.system(size: 12, weight: .semibold)).foregroundStyle(SwimTheme.cyan)
                    Text(archive.settings.coldReminderMinutes > 0 ? "\(archive.settings.coldReminderMinutes) min · toutes les séances" : "durée dans Réglages").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .tint(SwimTheme.cyan)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 2)
        .containerBackground(SwimTheme.background(archive.settings.background), for: .navigation)
    }
}

/// Page 2 — ouverte aussi par la complication : total de la semaine et départ immédiat.
struct WeeklyView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    private var accent: Color { SwimTheme.accent(archive.settings.accent) }
    private var weekLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM"
        let end = WeeklyStats.calendar.date(byAdding: .day, value: 6, to: archive.weekly.weekStart) ?? archive.weekly.weekStart
        return "\(formatter.string(from: archive.weekly.weekStart)) – \(formatter.string(from: end))"
    }
    var body: some View {
        VStack(spacing: 4) {
            PageHeader(title: "Cette semaine", color: accent)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                MetricNumber(value: archive.weekly.kilometersText, color: accent, size: 52)
                Text("km").font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
            }
            Text("\(archive.weekly.sessions) séance\(archive.weekly.sessions > 1 ? "s" : "") · \(weekLabel)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            CapsuleAction(title: "Démarrer · \(archive.settings.defaultMode.shortTitle)", systemImage: "play.fill", color: accent) {
                let mode = archive.settings.defaultMode
                Task { await workout.start(mode: mode) }
            }
            NavigationLink { DashboardView() } label: { Text("Dashboard").font(.system(size: 12)).frame(maxWidth: .infinity) }
        }
        .padding(.horizontal, 2)
        .containerBackground(SwimTheme.background(archive.settings.background), for: .navigation)
        .onAppear { Task { @MainActor in archive.refreshWeekly() } }
    }
}

/// Page 3 — accès aux écrans secondaires, en grille fixe.
struct MorePageView: View {
    @EnvironmentObject private var archive: LocalStore
    @State private var showHelp = false
    private var accent: Color { SwimTheme.accent(archive.settings.accent) }
    var body: some View {
        VStack(spacing: 6) {
            PageHeader(title: "Plus", color: accent)
            HStack(spacing: 6) {
                NavigationLink { DashboardView() } label: { tile("Dashboard", "chart.bar.xaxis") }
                NavigationLink { HistoryView() } label: { tile("Historique", "clock.arrow.circlepath") }
            }
            HStack(spacing: 6) {
                NavigationLink { SettingsView() } label: { tile("Réglages", "gearshape") }
                Button { showHelp = true } label: { tile("Commandes", "hand.tap") }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .containerBackground(SwimTheme.background(archive.settings.background), for: .navigation)
        .sheet(isPresented: $showHelp) { ControlsHelpView() }
    }
    private func tile(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(accent)
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ControlsHelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Dans l’eau").font(.headline)
                Text("Tourne la couronne pour choisir une page ou une commande. Le bouton Action valide ce qui est affiché.").font(.caption)
                ValueRow(title: "Action", value: "Fin de rép.", color: SwimTheme.orange)
                Text("Séance libre : Action termine l’exercice et passe au repos ; Action relance l’exercice suivant (ou reprise auto à la première longueur). Programme : pendant le repos, Action déclenche le départ anticipé.").font(.caption2)
                Text("Action + bouton latéral : pause / reprise.").font(.caption)
                Text("Tourne jusqu’à Fin, appuie sur Action, sélectionne Terminer à la couronne, puis appuie sur Action.").font(.caption)
                Text("Le verrouillage eau bloque le tactile. Maintiens la couronne pour le désactiver. L’appui long sur Action reste réservé au système.").font(.caption2).foregroundStyle(.secondary)
                Text("Configure d’abord Réglages de la montre → Bouton Action → Exercice → SwimUltra.").font(.caption2).foregroundStyle(SwimTheme.cyan)
            }.padding(.horizontal, 8)
        }
    }
}


/// Titre de page aligné à gauche, sur la ligne de l'horloge système (comme la maquette).
struct PageHeader: View {
    var title: String
    var color: Color
    var body: some View {
        HStack { Eyebrow(title: title, color: color); Spacer() }
            .padding(.leading, 4).padding(.top, 2)
    }
}
