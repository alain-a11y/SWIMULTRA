import SwiftUI
import WatchKit
import HealthKit

@main
struct SwimUltraApp: App {
    @WKApplicationDelegateAdaptor(SwimAppDelegate.self) var delegate
    @StateObject private var workout = WorkoutManager.shared
    @StateObject private var archive = LocalStore.shared
    @StateObject private var router = AppRouter()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(workout)
                .environmentObject(archive)
                .environmentObject(router)
                .tint(SwimTheme.accent(archive.settings.accent))
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { workout.foregroundRefresh(); archive.refreshWeekly() }
                }
                .onOpenURL { url in
                    // swimultra://weekly : ouvert par la complication.
                    if url.scheme == "swimultra", url.host == "weekly" { router.page = .weekly }
                }
        }
    }
}

enum AppPage: Hashable { case home, sessions, weekly, more }

/// Page courante de l'accueil ; pilotée aussi par la complication (URL scheme).
@MainActor
final class AppRouter: ObservableObject {
    @Published var page: AppPage = .home
}

final class SwimAppDelegate: NSObject, WKApplicationDelegate {
    private var automaticDepthRuntime: WKExtendedRuntimeSession?
    func applicationDidFinishLaunching() {
        // Poignet baissé : SwimUltra reste au premier plan (écran atténué) au lieu de revenir au cadran.
        // Pendant une séance, la session d'entraînement garde déjà l'app affichée.
        WKExtension.shared().isFrontmostTimeoutExtended = true
        Task { @MainActor in WorkoutManager.shared.restorePendingSummary() }
    }
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await WorkoutManager.shared.recover() }
    }
    func handle(_ workoutConfiguration: HealthKit.HKWorkoutConfiguration) {
        Task { @MainActor in
            let mode: SwimMode = workoutConfiguration.swimmingLocationType == .openWater ? .openWater : (workoutConfiguration.lapLength?.doubleValue(for: .meter()) == 50 ? .pool50 : .pool25)
            await WorkoutManager.shared.start(mode: mode)
        }
    }
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // Retain a system-created runtime; never create a competing dive session.
        // The system manages its expiry when the watch leaves the water.
        automaticDepthRuntime = extendedRuntimeSession
    }
}
