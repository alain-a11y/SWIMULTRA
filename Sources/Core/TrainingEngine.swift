import Foundation

/// Pure state machine: all times are workout elapsed seconds, excluding user pauses.
/// Programmed rest belongs to the workout but never to the swimming split's time.
///
/// Vocabulaire :
/// - exercice : un bloc du programme (ex. 8 × 100), ou en séance libre ce qui se passe entre deux appuis sur Action ;
/// - segment (split) : une répétition d'un bloc, un exercice libre, ou un drill.
struct TrainingEngine: Codable {
    enum Phase: String, Codable { case swimming, resting, complete }
    struct Step: Codable {
        var block: SwimBlock
        var repetition: Int
        var isLastInBlock: Bool
    }
    private(set) var steps: [Step] = []
    private(set) var index = 0
    private(set) var phase: Phase = .swimming
    private(set) var splitStarted = 0.0
    private(set) var distanceAtStart = 0.0
    private(set) var restDeadline: Double?
    private(set) var splits: [SwimSplit] = []
    private(set) var freeDrill = false
    private(set) var exerciseNumber = 1
    private(set) var exerciseStarted = 0.0
    private(set) var exerciseDistanceAtStart = 0.0
    var isStructured: Bool { !steps.isEmpty }
    var current: Step? { steps.indices.contains(index) ? steps[index] : nil }
    var isDrill: Bool { freeDrill || (phase == .swimming && current?.block.kind == .drill) }
    var correction: Double { splits.reduce(0) { total, split in total + (split.manualMeters.map { $0 - split.measuredMeters } ?? 0) } }
    /// Séance libre : repos ouvert entre deux exercices (pas de compte à rebours).
    var isFreeRest: Bool { !isStructured && phase == .resting }
    /// Durée du repos en cours (séance libre) : le segment de repos démarre à la fin de l'exercice.
    func freeRestSeconds(at elapsed: Double) -> Double { isFreeRest ? splitSeconds(at: elapsed) : 0 }
    var exerciseTitle: String {
        if freeDrill { return "Drill" }
        if isFreeRest { return "Repos" }
        if let current, phase != .complete { return current.block.title }
        return "Exercice \(exerciseNumber)"
    }

    init(plan: SwimPlan? = nil) {
        steps = plan?.blocks.flatMap { block in
            (1...max(1, block.repetitions)).map { Step(block: block, repetition: $0, isLastInBlock: $0 == max(1, block.repetitions)) }
        } ?? []
    }

    func splitSeconds(at elapsed: Double) -> Double { max(0, elapsed - splitStarted) }
    func splitMeters(at distance: Double) -> Double { max(0, distance - distanceAtStart) }
    func exerciseSeconds(at elapsed: Double) -> Double { max(0, elapsed - exerciseStarted) }
    func exerciseMeters(at distance: Double) -> Double { max(0, distance - exerciseDistanceAtStart) }
    func remainingRest(at elapsed: Double) -> Double { max(0, (restDeadline ?? elapsed) - elapsed) }

    @discardableResult
    mutating func tick(elapsed: Double, distance: Double) -> Bool {
        guard phase == .resting, let deadline = restDeadline, elapsed >= deadline else { return false }
        // If the process wakes late, preserve the scheduled departure time.
        beginNext(at: deadline, distance: distance)
        return true
    }

    /// Fin de répétition (programme), fin d'exercice (séance libre) ou fin de drill.
    mutating func mark(elapsed: Double, distance: Double, manualMeters: Double? = nil, activity: ActivityStats? = nil) {
        if freeDrill {
            appendSplit(title: "Drill", kind: .drill, elapsed: elapsed, distance: distance, manualMeters: manualMeters, activity: nil, target: nil)
            freeDrill = false
            restartSplit(at: elapsed, distance: distance)
            if !isStructured { enterFreeRest(at: elapsed, distance: distance) }
            return
        }
        guard phase == .swimming else { return }
        let kind: BlockKind = isDrill ? .drill : .swim
        let seconds = splitSeconds(at: elapsed)
        appendSplit(title: current?.block.title ?? "Exercice \(exerciseNumber)", kind: kind, elapsed: elapsed, distance: distance, manualMeters: manualMeters, activity: kind == .drill ? nil : activity, target: current?.block.distance)
        if !isStructured {
            // Fin d'exercice en séance libre : repos jusqu'au prochain appui (ou à la première longueur détectée).
            enterFreeRest(at: elapsed, distance: distance)
            return
        }
        guard let step = current else { return }
        if index == steps.count - 1 {
            phase = .complete
            restDeadline = nil
            return
        }
        // No trailing rest after the final repetition of a block.
        let rest = step.isLastInBlock ? 0 : (step.block.restRule == .fixed ? Double(step.block.restSeconds) : max(0, Double(step.block.restSeconds) - seconds))
        if rest > 0 {
            restDeadline = elapsed + rest
            phase = .resting
        } else {
            beginNext(at: elapsed, distance: distance)
        }
    }

    /// Programme : départ anticipé. Séance libre : démarre l'exercice suivant.
    mutating func skipRest(elapsed: Double, distance: Double) {
        guard phase == .resting else { return }
        if isStructured { beginNext(at: elapsed, distance: distance) }
        else { resumeFree(at: elapsed, distance: distance) }
    }

    /// Séance libre : reprise détectée (première longueur après le repos) sans appui sur Action.
    /// L'exercice démarre rétroactivement au début de cette longueur, pour ne pas perdre de temps de nage.
    @discardableResult
    mutating func autoResume(at swimStart: Double) -> Bool {
        guard isFreeRest, !freeDrill, swimStart > splitStarted else { return false }
        resumeFree(at: swimStart, distance: distanceAtStart)
        return true
    }

    /// Passe à l'exercice suivant. Programme : clôt la répétition en cours et saute les répétitions restantes du bloc.
    /// Séance libre : équivaut à un appui sur Action (fin d'exercice).
    mutating func nextExercise(elapsed: Double, distance: Double, activity: ActivityStats? = nil) {
        guard !freeDrill else { return }
        guard isStructured else {
            if phase == .resting { resumeFree(at: elapsed, distance: distance) }
            else if phase == .swimming && (splitSeconds(at: elapsed) > 0 || splitMeters(at: distance) > 0) { mark(elapsed: elapsed, distance: distance, activity: activity) }
            return
        }
        guard let step = current, phase != .complete else { return }
        if phase == .swimming && (splitSeconds(at: elapsed) > 0 || splitMeters(at: distance) > 0) {
            let kind: BlockKind = isDrill ? .drill : .swim
            appendSplit(title: step.block.title, kind: kind, elapsed: elapsed, distance: distance, manualMeters: nil, activity: kind == .drill ? nil : activity, target: step.block.distance)
        }
        var next = index + 1
        while next < steps.count && steps[next].block.id == step.block.id { next += 1 }
        index = next - 1
        beginNext(at: elapsed, distance: distance)
    }

    /// Démarre un drill à tout moment : séance libre, entre deux répétitions, ou après la fin du programme.
    /// Le temps du drill est mesuré ; la distance est saisie à la fin (mark avec manualMeters).
    mutating func beginFreeDrill(elapsed: Double, distance: Double, activity: ActivityStats? = nil) {
        guard !freeDrill else { return }
        if isStructured {
            if phase == .swimming && splitSeconds(at: elapsed) > 0 { mark(elapsed: elapsed, distance: distance, activity: activity) }
            if phase == .resting { beginNext(at: elapsed, distance: distance) }
        } else {
            // Le drill est un exercice à part : on clôt l'exercice en cours, puis on démarre le drill.
            if phase == .swimming && (splitSeconds(at: elapsed) > 0 || splitMeters(at: distance) > 0) { mark(elapsed: elapsed, distance: distance, activity: activity) }
            if phase == .resting { resumeFree(at: elapsed, distance: distance) }
        }
        restartSplit(at: elapsed, distance: distance)
        freeDrill = true
    }

    mutating func finish(elapsed: Double, distance: Double, activity: ActivityStats? = nil) {
        if freeDrill || (phase == .swimming && (splitSeconds(at: elapsed) > 0 || splitMeters(at: distance) > 0)) {
            mark(elapsed: elapsed, distance: distance, activity: activity)
        }
        phase = .complete
        restDeadline = nil
    }

    private mutating func appendSplit(title: String, kind: BlockKind, elapsed: Double, distance: Double, manualMeters: Double?, activity: ActivityStats?, target: Int?) {
        splits.append(SwimSplit(title: title, kind: kind, seconds: splitSeconds(at: elapsed), measuredMeters: splitMeters(at: distance), manualMeters: kind == .drill ? manualMeters.map { max(0, $0) } : nil, targetMeters: target, startElapsed: splitStarted, exercise: exerciseNumber, swimSeconds: activity?.swimSeconds, restSeconds: activity?.restSeconds, lengths: activity?.lengths, stroke: activity?.stroke))
    }

    private mutating func restartSplit(at elapsed: Double, distance: Double) {
        splitStarted = elapsed
        distanceAtStart = distance
    }

    private mutating func enterFreeRest(at elapsed: Double, distance: Double) {
        phase = .resting
        restDeadline = nil
        restartSplit(at: elapsed, distance: distance)
    }

    private mutating func resumeFree(at elapsed: Double, distance: Double) {
        phase = .swimming
        restartSplit(at: elapsed, distance: distance)
        startNewExercise(at: elapsed, distance: distance)
    }

    private mutating func startNewExercise(at elapsed: Double, distance: Double) {
        exerciseNumber += 1
        exerciseStarted = elapsed
        exerciseDistanceAtStart = distance
    }

    private mutating func beginNext(at elapsed: Double, distance: Double) {
        let previousBlock = current?.block.id
        index += 1
        restartSplit(at: elapsed, distance: distance)
        restDeadline = nil
        phase = index < steps.count ? .swimming : .complete
        if let next = current, next.block.id != previousBlock { startNewExercise(at: elapsed, distance: distance) }
    }
}
