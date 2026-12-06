import Foundation
import Combine
import HealthKit
import WatchKit
import CoreLocation
import AppIntents

enum WorkoutStatus: Equatable { case idle, preparing, countdown, starting, running, paused, finishing, summary }
enum WorkoutPanel: Equatable { case metrics, confirmEnd, confirmDiscard, drillDistance, effort, review }

struct WorkoutCheckpoint: Codable {
    var id: UUID
    var mode: SwimMode
    var planName: String?
    var start: Date
    var engine: TrainingEngine
    var elapsed: Double
    var measuredMeters: Double?
    var route: [RoutePoint]
    var temperatures: [TemperatureSample]
    var reminderFired: Bool
    var finalRecord: SwimRecord?
    var activity: ActivityTracker?
}

@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()
    let healthStore = HKHealthStore()
    let water = WaterSensor()
    let route = RouteRecorder()
    let archive = LocalStore.shared

    @Published private(set) var status: WorkoutStatus = .idle
    @Published private(set) var mode: SwimMode = .pool25
    @Published private(set) var engine = TrainingEngine()
    /// Détection nage / repos (longueurs HealthKit en bassin, progression de distance en eau libre).
    @Published private(set) var activity = ActivityTracker()
    @Published private(set) var elapsed = 0.0
    @Published private(set) var rawMeters: Double?
    @Published private(set) var heartRate: Double?
    @Published private(set) var heartRateDate: Date?
    @Published private(set) var meanHeartRate: Double?
    @Published private(set) var maximumHeartRate: Double?
    @Published private(set) var energy: Double?
    @Published private(set) var strokes: Double?
    @Published private(set) var countdown = 3
    @Published private(set) var summary: SwimRecord?
    @Published private(set) var reminderFired = false
    @Published private(set) var now = Date()
    @Published var message: String?
    @Published var panel: WorkoutPanel = .metrics
    @Published var crownPosition = 0.0
    @Published var drillMeters = 0.0
    @Published private(set) var drillSeconds = 0.0
    /// Effort 0–10 saisi à la fin, comme l'app Exercice d'Apple.
    @Published var effort = 5.0
    /// Séance lancée par le bouton Action (il gère alors exo suivant et pause).
    @Published private(set) var startedFromAction = false
    /// Séance « Eau froide » : page température en 2e position, rappel de durée propre à la séance.
    @Published private(set) var coldSession = false
    /// Rappel de durée actif pour cette séance (0 = aucun).
    @Published private(set) var reminderMinutes = 0
    private var runningBeforeFinish = false
    private var pendingCold = false
    @Published var confirmChoice = 0.0

    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var timer: Timer?
    private var startDate = Date()
    private var workoutID = UUID()
    private var planName: String?
    private var collecting = false
    private var finishing = false
    private var launchToken = UUID()
    private var lastActionDate = Date.distantPast
    private var lastCheckpoint = Date.distantPast
    private var lastRestSecond: Int?
    private var drillEndElapsed = 0.0
    private var drillEndDistance = 0.0
    private var resumeAfterDrill = false
    private var drillResumePending = false
    private var endRequested = false

    var isActive: Bool { [.starting, .running, .paused, .finishing].contains(status) }
    var displayedMeters: Double? { rawMeters.map { max(0, $0 + engine.correction) } }
    var currentHR: Double? {
        guard let heartRateDate, now.timeIntervalSince(heartRateDate) <= 20 else { return nil }
        return heartRate
    }
    /// Pages couronne, selon les réglages et le mode de lancement.
    var pages: [LivePage] { LivePage.visible(settings: archive.settings, startedFromAction: startedFromAction, cold: coldSession) }
    var lastPage: Int { pages.count - 1 }
    var selectedPage: Int { min(lastPage, max(0, Int(crownPosition.rounded()))) }
    var currentPage: LivePage { pages[selectedPage] }

    // Technique : exercice en cours (ou celui qui vient de finir pendant le repos) et séance.
    private var exerciseWindowEnd: Double { engine.isFreeRest ? engine.splitStarted : elapsed }
    var exerciseTechnique: ActivityStats { activity.stats(from: engine.exerciseStarted, to: exerciseWindowEnd) }
    var exerciseStrokes: Double { activity.strokes(from: engine.exerciseStarted, to: exerciseWindowEnd) }
    var sessionTechnique: ActivityStats { activity.stats(from: 0, to: elapsed) }
    var exerciseSwolf: Double? { mode.poolLength == nil ? nil : ActivityTracker.swolf(swimSeconds: exerciseTechnique.swimSeconds, strokes: exerciseStrokes, lengths: exerciseTechnique.lengths) }
    var sessionSwolf: Double? { mode.poolLength == nil ? nil : ActivityTracker.swolf(swimSeconds: sessionTechnique.swimSeconds, strokes: strokes ?? 0, lengths: sessionTechnique.lengths) }
    /// Repos affiché sur l'écran principal : repos en cours s'il y en a un, sinon cumul de l'exercice.
    var restDisplay: (seconds: Double, live: Bool) {
        if engine.isFreeRest { return (engine.freeRestSeconds(at: elapsed), true) }
        if engine.phase == .resting { return (restRemaining, true) }
        if let rest = detectedRest { return (rest, true) }
        return (exerciseActivity.restSeconds, false)
    }
    var totalWallTime: Double { max(0, now.timeIntervalSince(startDate)) }
    var restRemaining: Double { engine.remainingRest(at: elapsed) }
    /// Nage / repos depuis le début de la répétition (ou de l'exercice libre).
    var splitActivity: ActivityStats { activity.stats(from: engine.splitStarted, to: elapsed) }
    var exerciseActivity: ActivityStats { activity.stats(from: engine.exerciseStarted, to: elapsed) }
    var exerciseMeters: Double { engine.exerciseMeters(at: rawMeters ?? 0) }
    /// Repos en cours (s), nil pendant la nage. Pas de repos détecté pendant un drill.
    var detectedRest: Double? { engine.isDrill ? nil : activity.currentRest(at: elapsed, since: engine.exerciseStarted) }
    /// Allure réelle de l'exercice : temps de nage détecté / distance, repos exclus.
    var exercisePace: Double? {
        let meters = exerciseMeters
        let swim = exerciseActivity.swimSeconds
        return !engine.isDrill && meters > 0 && swim > 0 ? swim * 100 / meters : nil
    }
    /// Allure moyenne de la séance sur le temps de nage réel, drills exclus.
    var sessionPace: Double? {
        let done = engine.splits.filter { $0.kind == .swim }
        var meters = done.reduce(0) { $0 + $1.meters }
        var swim = done.reduce(0) { $0 + ($1.swimSeconds ?? $1.seconds) }
        if !engine.isDrill && engine.phase == .swimming {
            meters += engine.splitMeters(at: rawMeters ?? 0)
            swim += splitActivity.swimSeconds
        }
        return meters > 0 && swim > 0 ? swim * 100 / meters : nil
    }

    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.workoutEffortScore), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceSwimming), HKQuantityType(.swimmingStrokeCount)]
    }
    private var shareTypes: Set<HKSampleType> { [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.workoutEffortScore)] }

    func requestHealthAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw SwimError.unavailable }
        let share = shareTypes
        // Déjà répondu (accepté ou refusé) : ne pas redemander, la feuille ne réapparaîtrait pas.
        let undecided = share.contains { healthStore.authorizationStatus(for: $0) == .notDetermined }
        if undecided {
            // La feuille Santé peut ne jamais s'afficher (simulateur, montre verrouillée…) et l'appel ne rend
            // alors jamais la main : on borne l'attente pour ne pas rester bloqué sur « Préparation ».
            let answered = try await Self.authorize(healthStore, share: share, read: readTypes, timeout: 30)
            guard answered else { throw SwimError.authorizationTimeout }
        }
        // HealthKit never reveals whether reading individual metrics was denied.
        guard healthStore.authorizationStatus(for: HKObjectType.workoutType()) != .sharingDenied else { throw SwimError.authorization }
    }

    /// requestAuthorization avec délai maximal. Renvoie false si aucune réponse n'arrive à temps.
    private static func authorize(_ store: HKHealthStore, share: Set<HKSampleType>, read: Set<HKObjectType>, timeout: TimeInterval) async throws -> Bool {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
            let gate = ResumeOnce()
            store.requestAuthorization(toShare: share, read: read) { _, error in
                gate.run { if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: true) } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { gate.run { continuation.resume(returning: false) } }
        }
    }

    func start(mode: SwimMode, plan: SwimPlan? = nil, cold: Bool = false) async {
        guard status == .idle else { return }
        startedFromAction = false
        pendingCold = cold
        let token = UUID()
        launchToken = token
        status = .preparing
        do {
            try await requestHealthAuthorization()
            guard launchToken == token else { return }
            status = .countdown
            for value in stride(from: 3, through: 1, by: -1) {
                countdown = value
                play(.click)
                try await Task.sleep(nanoseconds: 1_000_000_000)
                guard launchToken == token else { return }
            }
            try createSession(mode: mode, plan: plan)
            try await beginCollection()
        } catch {
            guard launchToken == token else { return }
            abortStart(error)
        }
    }

    /// StartWorkoutIntent must return promptly, even if authorization needs UI.
    func startFromAction(mode: SwimMode) throws {
        guard status == .idle else { return }
        startedFromAction = true
        pendingCold = false
        try createSession(mode: mode, plan: nil)
        Task { @MainActor in
            do { try await requestHealthAuthorization(); try await beginCollection() }
            catch { abortStart(error) }
        }
    }

    func cancelStart() {
        guard status == .preparing || status == .countdown else { return }
        launchToken = UUID()
        status = .idle
    }

    private func createSession(mode: SwimMode, plan: SwimPlan?) throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw SwimError.unavailable }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .swimming
        configuration.locationType = mode == .openWater ? .outdoor : .indoor
        configuration.swimmingLocationType = mode == .openWater ? .openWater : .pool
        if let length = mode.poolLength { configuration.lapLength = HKQuantity(unit: .meter(), doubleValue: length) }
        let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        self.mode = mode
        planName = plan?.name
        engine = TrainingEngine(plan: plan)
        activity = ActivityTracker()
        effort = 5
        coldSession = pendingCold
        let settings = archive.settings
        reminderMinutes = pendingCold ? settings.coldReminderMinutes : (settings.coldReminderEnabled ? settings.coldReminderMinutes : 0)
        elapsed = 0
        rawMeters = nil
        heartRate = nil
        heartRateDate = nil
        meanHeartRate = nil
        maximumHeartRate = nil
        energy = nil
        strokes = nil
        summary = nil
        reminderFired = false
        finishing = false
        collecting = false
        endRequested = false
        drillResumePending = false
        panel = .metrics
        crownPosition = 0
        lastRestSecond = nil
        workoutID = UUID()
        startDate = Date()
        now = startDate
        session = newSession
        newSession.delegate = self
        builder = newSession.associatedWorkoutBuilder()
        builder?.delegate = self
        status = .starting
        newSession.startActivity(with: startDate)
    }

    private func beginCollection() async throws {
        guard let session, let builder, status == .starting else { throw SwimError.noSession }
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: session.workoutConfiguration)
        try await builder.beginCollection(at: startDate)
        guard self.session === session, self.builder === builder else { throw SwimError.noSession }
        collecting = true
        status = session.state == .paused ? .paused : .running
        startServices()
        startTicker()
        checkpoint()
        play(.start)
        if archive.settings.waterLock { WKInterfaceDevice.current().enableWaterLock() }
        await donateAction()
    }

    private func startServices() {
        water.start(enabled: archive.settings.waterSensor)
        if mode == .openWater { route.start() }
    }
    private func abortStart(_ error: Error) {
        collecting = false
        builder?.discardWorkout()
        session?.end()
        session = nil
        builder = nil
        timer?.invalidate()
        water.stop()
        route.stop()
        status = .idle
        message = error.localizedDescription
    }
    private func startTicker() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    private func tick() {
        now = Date()
        if let builder { elapsed = builder.elapsedTime(at: now) }
        if status == .running && panel != .drillDistance {
            if engine.tick(elapsed: elapsed, distance: rawMeters ?? 0) { play(.start); lastRestSecond = nil }
            if engine.phase == .resting {
                let second = Int(ceil(restRemaining))
                if second != lastRestSecond && [10, 3, 2, 1].contains(second) { play(.click) }
                lastRestSecond = second
            }
        }
        // Wall time deliberately continues during pause: this is a user reminder,
        // not a measurement of immersion or a safe exposure duration.
        if reminderMinutes > 0 && !reminderFired && totalWallTime >= Double(reminderMinutes * 60) {
            reminderFired = true
            play(.notification)
        }
        if now.timeIntervalSince(lastCheckpoint) >= 10 { checkpoint() }
    }

    private var finishingScreens: Bool { [.drillDistance, .effort, .review].contains(panel) }
    func pause() {
        guard status == .running, !finishingScreens else { return }
        session?.pause()
    }
    func resume() {
        guard status == .paused, !finishingScreens else { return }
        session?.resume()
    }
    func togglePause() { status == .paused ? resume() : pause() }
    func lockWater() { guard isActive else { return }; WKInterfaceDevice.current().enableWaterLock() }

    func primaryAction() {
        guard [.running, .paused].contains(status), Date().timeIntervalSince(lastActionDate) > 0.5 else { return }
        lastActionDate = Date()
        if panel == .confirmEnd {
            // Couronne : 0 Terminer · 1 Continuer · 2 Abandonner
            switch Int(confirmChoice.rounded()) {
            case 0: requestFinish()
            case 2: askDiscard()
            default: cancelEnd()
            }
            return
        }
        if panel == .effort { showReview(); return }
        if panel == .review {
            if confirmChoice >= 0.5 { resumeFromReview() } else { saveAndClose() }
            return
        }
        if panel == .confirmDiscard {
            if confirmChoice >= 0.5 { discardWorkout() } else { panel = .confirmEnd; confirmChoice = 0 }
            return
        }
        if panel == .drillDistance { confirmDrill(); return }
        switch currentPage {
        case .next: nextExercise()
        case .pause: togglePause()
        case .drill: toggleDrill()
        case .end: showEndConfirmation()
        default: markRepetition()
        }
    }
    func markRepetition() {
        guard status == .running, panel == .metrics else { return }
        tick()
        if engine.isDrill { showDrillDistance(); return }
        if engine.phase == .resting {
            engine.skipRest(elapsed: elapsed, distance: rawMeters ?? 0)
            play(.start)
        } else if engine.phase == .swimming {
            engine.mark(elapsed: elapsed, distance: rawMeters ?? 0, activity: splitActivity)
            play(.success)
        } else { showEndConfirmation() }
        checkpoint()
    }
    func toggleDrill() {
        guard status == .running else { return }
        tick()
        if engine.isDrill { showDrillDistance(); return }
        engine.beginFreeDrill(elapsed: elapsed, distance: rawMeters ?? 0, activity: splitActivity)
        crownPosition = 0
        play(.directionUp)
        checkpoint()
    }
    /// Exercice suivant : clôt l'exercice en cours (temps, distance, nage/repos) et passe au suivant.
    func nextExercise() {
        guard status == .running, panel == .metrics else { return }
        tick()
        if engine.isDrill { showDrillDistance(); return }
        guard engine.phase != .complete else { showEndConfirmation(); return }
        engine.nextExercise(elapsed: elapsed, distance: rawMeters ?? 0, activity: splitActivity)
        crownPosition = 0
        lastRestSecond = nil
        play(.directionUp)
        checkpoint()
    }
    private func showDrillDistance() {
        drillEndElapsed = elapsed
        drillEndDistance = rawMeters ?? 0
        drillSeconds = engine.splitSeconds(at: elapsed)
        let length = mode.poolLength ?? 25
        drillMeters = (engine.splitMeters(at: drillEndDistance) / length).rounded() * length
        resumeAfterDrill = status == .running
        panel = .drillDistance
        session?.pause()
        play(.click)
    }
    private func confirmDrill() {
        engine.mark(elapsed: drillEndElapsed, distance: drillEndDistance, manualMeters: drillMeters)
        panel = .metrics
        crownPosition = 0
        if resumeAfterDrill {
            if session?.state == .paused { session?.resume() }
            else { drillResumePending = true }
        }
        checkpoint()
        play(.success)
    }
    func showEndConfirmation() {
        guard [.running, .paused].contains(status), !finishingScreens else { return }
        panel = .confirmEnd
        confirmChoice = 0
    }
    func cancelEnd() { panel = .metrics; crownPosition = 0 }
    /// Deuxième confirmation avant de jeter la séance (rien n'est enregistré, ni dans SwimUltra ni dans Santé).
    func askDiscard() {
        guard [.running, .paused].contains(status) else { return }
        panel = .confirmDiscard
        confirmChoice = 0
        play(.retry)
    }
    /// Abandon : la séance est supprimée sans sauvegarde locale ni écriture dans Santé.
    func discardWorkout() {
        guard [.running, .paused].contains(status), !endRequested else { return }
        endRequested = true
        let ending = session
        // Détacher d'abord la session : le délégué ignorera la fin et ne lancera pas l'enregistrement.
        session = nil
        collecting = false
        timer?.invalidate()
        timer = nil
        builder?.discardWorkout()
        builder = nil
        ending?.end()
        route.stop()
        water.stop()
        archive.removeCheckpoint()
        summary = nil
        panel = .metrics
        crownPosition = 0
        confirmChoice = 0
        status = .idle
        play(.failure)
    }
    /// « Terminer » : la séance est mise en pause (le chrono s'arrête), puis effort, puis récapitulatif.
    /// Rien n'est enregistré avant « Terminer » sur le récapitulatif ; « Reprendre » relance la séance.
    func requestFinish() {
        guard [.running, .paused].contains(status), !endRequested else { return }
        if engine.isDrill && panel != .drillDistance {
            panel = .metrics
            showDrillDistance()
            message = "Valide d’abord la distance du drill, puis termine la séance."
            return
        }
        tick()
        runningBeforeFinish = status == .running
        if runningBeforeFinish { session?.pause() }
        panel = .effort
        play(.click)
    }
    private func showReview() {
        guard panel == .effort else { return }
        tick()
        confirmChoice = 0
        panel = .review
        play(.click)
    }
    func resumeFromReview() {
        guard panel == .review else { return }
        panel = .metrics
        crownPosition = 0
        if runningBeforeFinish && session?.state == .paused { session?.resume() }
    }
    func saveAndClose() {
        guard panel == .review, [.running, .paused].contains(status), !endRequested else { return }
        endRequested = true
        panel = .metrics
        status = .finishing
        session?.end()
    }

    private func finalize(at end: Date, sessionError: String? = nil) async {
        guard !finishing, collecting else { return }
        finishing = true
        status = .finishing
        timer?.invalidate()
        timer = nil
        now = end
        if let builder { elapsed = builder.elapsedTime(at: end) }
        route.stop()
        water.stop()
        var record = SwimRecord(id: workoutID, date: startDate, endDate: end, mode: mode, planName: planName, measuredMeters: rawMeters, correctedMeters: engine.correction == 0 ? nil : displayedMeters, duration: elapsed, meanHeartRate: meanHeartRate, maxHeartRate: maximumHeartRate, energy: energy, strokeCount: strokes, temperatures: water.samples, splits: engine.splits, route: route.points, healthKitID: nil, healthSaveError: sessionError)
        checkpoint(finalRecord: record)
        if let builder {
            do {
                // Keep manually entered drill distance in app metadata. Do not
                // inject distance samples on top of Apple's automatic samples.
                try await builder.addMetadata(["fr.swimultra.recordID": workoutID.uuidString, "fr.swimultra.drillCorrectionMeters": engine.correction])
                let routeBuilder = mode == .openWater ? builder.seriesBuilder(for: HKSeriesType.workoutRoute()) as? HKWorkoutRouteBuilder : nil
                if let routeBuilder, !route.points.isEmpty {
                    do { try await insertRoute(route.points, into: routeBuilder) }
                    catch { record.routeSaveError = error.localizedDescription }
                }
                try await builder.endCollection(at: end)
                updateStatistics()
                let workout = try await builder.finishWorkout()
                record.healthSaved = true
                record.healthKitID = workout?.uuid
                record.effort = Int(effort.rounded())
                if let workout {
                    do { try await relateEffort(Int(effort.rounded()), to: workout) }
                    catch { record.effortSaveError = error.localizedDescription }
                }
                if let routeBuilder, let workout, !route.points.isEmpty, record.routeSaveError == nil {
                    do { try await finishRoute(routeBuilder, workout: workout) }
                    catch { record.routeSaveError = error.localizedDescription }
                } else if !route.points.isEmpty && workout == nil {
                    record.routeSaveError = "La route reste locale : le résultat Santé était inaccessible au moment de l’enregistrement."
                }
            } catch { record.healthSaveError = error.localizedDescription }
        } else { record.healthSaveError = "Le collecteur Santé est indisponible." }
        updateStatistics()
        engine.finish(elapsed: elapsed, distance: rawMeters ?? 0, activity: splitActivity)
        record.measuredMeters = rawMeters
        record.correctedMeters = engine.correction == 0 ? nil : displayedMeters
        record.meanHeartRate = meanHeartRate
        record.maxHeartRate = maximumHeartRate
        record.energy = energy
        record.strokeCount = strokes
        record.splits = engine.splits
        checkpoint(finalRecord: record)
        record.effort = Int(effort.rounded())
        record.cold = coldSession ? true : nil
        summary = record
        persistSummary()
        collecting = false
        session = nil
        builder = nil
        panel = .metrics
        play(.stop)
        // Tout est enregistré : retour direct à l'accueil. Sinon on garde le résumé pour réessayer.
        if record.healthSaved && archive.errorMessage == nil { summary = nil; status = .idle }
        else { status = .summary }
    }

    func persistSummary() {
        guard let summary else { return }
        do { try archive.save(summary); archive.removeCheckpoint() }
        catch { archive.errorMessage = "Séance non sauvegardée localement : \(error.localizedDescription)" }
    }
    /// Supprime une séance de l'historique, et de Santé si demandé (seuls les entraînements créés par SwimUltra peuvent l'être).
    func deleteRecord(_ record: SwimRecord, fromHealth: Bool) async {
        archive.deleteRecord(record.id)
        guard fromHealth, let uuid = record.healthKitID else { return }
        let store = healthStore
        let error: Error? = await withCheckedContinuation { continuation in
            store.deleteObjects(of: HKObjectType.workoutType(), predicate: HKQuery.predicateForObject(with: uuid)) { _, _, error in
                continuation.resume(returning: error)
            }
        }
        if let error { message = "Supprimée de SwimUltra, mais pas de Santé : \(error.localizedDescription)" }
    }
    /// Effort relié à l'entraînement : c'est ce que l'app Forme utilise pour la Charge d'entraînement.
    private func relateEffort(_ value: Int, to workout: HKWorkout) async throws {
        let sample = HKQuantitySample(type: HKQuantityType(.workoutEffortScore), quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(min(10, max(0, value)))), start: workout.startDate, end: workout.endDate)
        try await healthStore.relateWorkoutEffortSample(sample, with: workout, activity: nil)
    }
    func dismissSummary() {
        guard status == .summary, archive.errorMessage == nil else { return }
        summary = nil
        status = .idle
    }
    private func checkpoint(finalRecord: SwimRecord? = nil) {
        guard collecting || finalRecord != nil else { return }
        let value = WorkoutCheckpoint(id: workoutID, mode: mode, planName: planName, start: startDate, engine: engine, elapsed: elapsed, measuredMeters: rawMeters, route: route.points, temperatures: water.samples, reminderFired: reminderFired, finalRecord: finalRecord, activity: activity)
        do { try archive.write(value, name: "active.json"); lastCheckpoint = Date() }
        catch { archive.errorMessage = "Sauvegarde intermédiaire : \(error.localizedDescription)" }
    }
    func restorePendingSummary() {
        guard status == .idle else { return }
        do {
            let checkpoint: WorkoutCheckpoint? = try archive.load("active.json", fallback: Optional<WorkoutCheckpoint>.none)
            if let final = checkpoint?.finalRecord { summary = final; status = .summary; persistSummary() }
        } catch { archive.errorMessage = "Récupération : \(error.localizedDescription)" }
    }
    func recover() async {
        guard session == nil else { return }
        do {
            guard let recovered = try await healthStore.recoverActiveWorkoutSession() else { restorePendingSummary(); return }
            let saved: WorkoutCheckpoint? = try archive.load("active.json", fallback: Optional<WorkoutCheckpoint>.none)
            session = recovered
            recovered.delegate = self
            let b = recovered.associatedWorkoutBuilder()
            builder = b
            b.delegate = self
            b.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: recovered.workoutConfiguration)
            startDate = b.startDate ?? Date()
            mode = saved?.mode ?? (recovered.workoutConfiguration.swimmingLocationType == .openWater ? .openWater : .pool25)
            workoutID = saved?.id ?? UUID()
            planName = saved?.planName
            engine = saved?.engine ?? TrainingEngine()
            activity = saved?.activity ?? ActivityTracker()
            reminderFired = saved?.reminderFired ?? false
            collecting = true
            finishing = false
            endRequested = false
            status = recovered.state == .paused ? .paused : .running
            startServices()
            if let saved { route.restore(points: saved.route); water.restore(samples: saved.temperatures) }
            if status == .paused { route.pause() }
            updateStatistics()
            ingestLaps(from: b)
            tick()
            startTicker()
            await donateAction()
            message = "Séance récupérée. Vérifie la répétition en cours."
        } catch { message = "Récupération impossible : \(error.localizedDescription)" }
    }
    func foregroundRefresh() { if collecting { tick() } }
    private func donateAction() async {
        do { try await StartSwimIntent(style: mode).donate(result: .result(actionButtonIntent: SwimActionIntent())) }
        catch { message = "Bouton Action indisponible : \(error.localizedDescription)" }
    }
    private func play(_ type: WKHapticType) { if archive.settings.haptics { WKInterfaceDevice.current().play(type) } }

    private func updateStatistics() {
        guard let builder else { return }
        if let stats = builder.statistics(for: HKQuantityType(.distanceSwimming)), let sum = stats.sumQuantity() {
            let meters = sum.doubleValue(for: .meter())
            rawMeters = meters
            activity.observeDistance(elapsed: builder.elapsedTime(at: Date()), meters: meters)
            autoResumeIfSwimming()
        }
        if let stats = builder.statistics(for: HKQuantityType(.swimmingStrokeCount)), let sum = stats.sumQuantity() {
            let total = sum.doubleValue(for: .count())
            strokes = total
            activity.observeStrokes(elapsed: builder.elapsedTime(at: Date()), total: total)
        }
        if let stats = builder.statistics(for: HKQuantityType(.activeEnergyBurned)), let sum = stats.sumQuantity() { energy = sum.doubleValue(for: .kilocalorie()) }
        if let stats = builder.statistics(for: HKQuantityType(.heartRate)) {
            let unit = HKUnit.count().unitDivided(by: .minute())
            heartRate = stats.mostRecentQuantity()?.doubleValue(for: unit)
            heartRateDate = stats.mostRecentQuantityDateInterval()?.end
            meanHeartRate = stats.averageQuantity()?.doubleValue(for: unit)
            maximumHeartRate = stats.maximumQuantity()?.doubleValue(for: unit)
        }
    }
    /// Longueurs détectées par watchOS (bassin) : chaque événement `.lap` porte le début et la fin de la longueur
    /// et le style de nage. Ce sont elles qui séparent le temps de nage du repos.
    private func ingestLaps(from builder: HKLiveWorkoutBuilder) {
        let length = mode.poolLength ?? 0
        for event in builder.workoutEvents where event.type == .lap {
            let start = builder.elapsedTime(at: event.dateInterval.start)
            let end = builder.elapsedTime(at: event.dateInterval.end)
            activity.addLap(start: start, end: end, meters: length, stroke: Self.strokeName(event.metadata?[HKMetadataKeySwimmingStrokeStyle]))
        }
        autoResumeIfSwimming()
    }
    /// Séance libre en repos : si la montre détecte une nouvelle longueur (ou une reprise de progression en eau libre),
    /// l'exercice suivant démarre seul, daté du début de cette longueur. Filet de sécurité si Action n'a pas été pressé.
    private func autoResumeIfSwimming() {
        guard status == .running, panel == .metrics, engine.isFreeRest else { return }
        let restStart = engine.splitStarted
        let resumedAt: Double?
        if activity.hasLaps {
            resumedAt = activity.intervals.first(where: { $0.fromLap && $0.start > restStart + 0.5 })?.start
        } else {
            // Eau libre : au moins 10 s de progression après le début du repos.
            resumedAt = activity.intervals.first(where: { $0.end > restStart + 10 }).map { max($0.start, restStart) }
        }
        guard let resumedAt, engine.autoResume(at: resumedAt) else { return }
        play(.start)
        checkpoint()
    }
    static func strokeName(_ value: Any?) -> String? {
        guard let raw = (value as? NSNumber)?.intValue, let style = HKSwimmingStrokeStyle(rawValue: raw) else { return nil }
        switch style {
        case .freestyle: return "Crawl"
        case .backstroke: return "Dos"
        case .breaststroke: return "Brasse"
        case .butterfly: return "Papillon"
        case .kickboard: return "Planche"
        case .mixed: return "Mixte"
        default: return nil
        }
    }
    private func insertRoute(_ points: [RoutePoint], into routeBuilder: HKWorkoutRouteBuilder) async throws {
        for lower in stride(from: 0, to: points.count, by: 500) {
            let locations = points[lower..<min(lower + 500, points.count)].map { CLLocation(coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude), altitude: $0.altitude, horizontalAccuracy: $0.accuracy, verticalAccuracy: -1, timestamp: $0.date) }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                routeBuilder.insertRouteData(locations) { success, error in
                    if let error { continuation.resume(throwing: error) }
                    else if success { continuation.resume() }
                    else { continuation.resume(throwing: SwimError.route) }
                }
            }
        }
    }
    private func finishRoute(_ routeBuilder: HKWorkoutRouteBuilder, workout: HKWorkout) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            routeBuilder.finishRoute(with: workout, metadata: nil) { _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            if toState == .ended { await self.finalize(at: date); return }
            guard self.collecting, !self.endRequested else { return }
            if toState == .paused {
                self.status = .paused
                self.route.pause()
                self.play(.stop)
                if self.drillResumePending { self.drillResumePending = false; self.session?.resume() }
            }
            else if toState == .running { self.status = .running; if self.mode == .openWater { self.route.resume() }; self.play(.start) }
            self.tick()
            self.checkpoint()
        }
    }
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            if self.collecting { await self.finalize(at: Date(), sessionError: error.localizedDescription) }
            else { self.abortStart(error) }
        }
    }
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        Task { @MainActor in
            guard self.builder === workoutBuilder else { return }
            self.ingestLaps(from: workoutBuilder)
        }
    }
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in
            guard self.builder === workoutBuilder else { return }
            self.updateStatistics()
        }
    }
}

enum SwimError: LocalizedError {
    case unavailable, authorization, authorizationTimeout, noSession, route
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Santé est indisponible sur cet appareil."
        case .authorization: return "Santé refuse l’enregistrement des entraînements. Sur la montre : Réglages → Santé → Apps → SwimUltra (ou sur l’iPhone : app Santé → Partage → Apps), puis autorise Entraînements."
        case .authorizationTimeout: return "La demande d’autorisation Santé ne s’est pas affichée. Réessaie depuis Réglages → Autorisations Santé, montre déverrouillée. Sinon autorise SwimUltra dans Réglages → Santé → Apps."
        case .noSession: return "Aucune séance active."
        case .route: return "La route GPS n’a pas été enregistrée dans Santé."
        }
    }
}

/// Garantit qu'une continuation n'est reprise qu'une seule fois (réponse HealthKit ou délai dépassé).
final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func run(_ body: () -> Void) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { body() }
    }
}
