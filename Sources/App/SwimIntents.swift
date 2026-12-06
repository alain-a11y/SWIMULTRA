import AppIntents

extension SwimMode: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Natation"
    static var caseDisplayRepresentations: [SwimMode: DisplayRepresentation] = [
        .pool25: DisplayRepresentation(title: "Bassin 25 m"),
        .pool50: DisplayRepresentation(title: "Bassin 50 m"),
        .openWater: DisplayRepresentation(title: "Eau libre")
    ]
}

struct StartSwimIntent: StartWorkoutIntent {
    static var title: LocalizedStringResource = "Démarrer SwimUltra"
    static var suggestedWorkouts: [StartSwimIntent] { SwimMode.allCases.map { StartSwimIntent(style: $0) } }
    @Parameter(title: "Séance") var workoutStyle: SwimMode
    init() { workoutStyle = .pool25 }
    init(style: SwimMode) { workoutStyle = style }
    var displayRepresentation: DisplayRepresentation { SwimMode.caseDisplayRepresentations[workoutStyle] ?? DisplayRepresentation(title: "Natation") }
    @MainActor func perform() async throws -> some IntentResult {
        try WorkoutManager.shared.startFromAction(mode: workoutStyle)
        return .result()
    }
}

struct SwimActionIntent: AppIntent {
    static var title: LocalizedStringResource = "Marquer ou confirmer"
    @MainActor func perform() async throws -> some IntentResult {
        WorkoutManager.shared.primaryAction()
        return .result()
    }
}

struct PauseSwimIntent: PauseWorkoutIntent {
    static var title: LocalizedStringResource = "Mettre la nage en pause"
    @MainActor func perform() async throws -> some IntentResult {
        WorkoutManager.shared.pause()
        return .result()
    }
}

struct ResumeSwimIntent: ResumeWorkoutIntent {
    static var title: LocalizedStringResource = "Reprendre la nage"
    @MainActor func perform() async throws -> some IntentResult {
        WorkoutManager.shared.resume()
        return .result()
    }
}
