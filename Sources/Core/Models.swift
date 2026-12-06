import Foundation

enum SwimMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pool25, pool50, openWater
    var id: Self { self }
    var title: String {
        switch self { case .pool25: return "Bassin 25 m"; case .pool50: return "Bassin 50 m"; case .openWater: return "Eau libre" }
    }
    var shortTitle: String {
        switch self { case .pool25: return "25 m"; case .pool50: return "50 m"; case .openWater: return "Eau libre" }
    }
    var poolLength: Double? {
        switch self { case .pool25: return 25; case .pool50: return 50; case .openWater: return nil }
    }
}

enum BlockKind: String, Codable, CaseIterable { case swim, drill }
enum RestRule: String, Codable, CaseIterable {
    case fixed, sendOff
    var title: String { self == .fixed ? "Repos fixe" : "Départ toutes les" }
}

struct SwimBlock: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = "Nage libre"
    var kind: BlockKind = .swim
    var repetitions = 8
    var distance = 100
    var restRule: RestRule = .sendOff
    var restSeconds = 100
    var description: String { "\(repetitions) × \(distance) m · \(restRule == .fixed ? "repos" : "départ") \(SwimFormat.time(Double(restSeconds)))" }
}

struct SwimPlan: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "Ma séance"
    var blocks: [SwimBlock] = [SwimBlock()]
    var totalDistance: Int { blocks.reduce(0) { $0 + $1.repetitions * $1.distance } }
    static var examples: [SwimPlan] {
        [SwimPlan(name: "8 × 100", blocks: [
            SwimBlock(title: "Échauffement", repetitions: 1, distance: 400, restRule: .fixed, restSeconds: 0),
            SwimBlock(),
            SwimBlock(title: "Retour au calme", repetitions: 1, distance: 200, restRule: .fixed, restSeconds: 0)
        ]), SwimPlan(name: "Technique + drill", blocks: [
            SwimBlock(title: "Échauffement", repetitions: 1, distance: 300, restRule: .fixed, restSeconds: 0),
            SwimBlock(title: "Battements", kind: .drill, repetitions: 4, distance: 50, restRule: .fixed, restSeconds: 20),
            SwimBlock(title: "Nage complète", repetitions: 6, distance: 100, restRule: .fixed, restSeconds: 20),
            SwimBlock(title: "Retour au calme", repetitions: 1, distance: 200, restRule: .fixed, restSeconds: 0)
        ])]
    }
}

struct SwimSettings: Codable {
    var defaultMode: SwimMode = .pool25
    var accent = "lime"
    var background = "indigo"
    var waterLock = true
    var waterSensor = true
    var haptics = true
    var coldReminderEnabled = false
    // No default duration and no temperature-derived safety threshold.
    var coldReminderMinutes = 0
    // Pages affichées pendant la séance (le principal et « Terminer » sont toujours là).
    var showTechnique = true
    var showHeart = true
    var showEnvironment = true
    var showNextPage = true
    var showPausePage = true
    var showDrillPage = true
    /// Séance lancée par le bouton Action : il gère déjà exo suivant et pause, on masque ces deux pages.
    var autoHideWithAction = true
}

extension SwimSettings {
    /// Décodage tolérant : les réglages enregistrés par une version précédente restent valides.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultMode = try c.decodeIfPresent(SwimMode.self, forKey: .defaultMode) ?? defaultMode
        accent = try c.decodeIfPresent(String.self, forKey: .accent) ?? accent
        background = try c.decodeIfPresent(String.self, forKey: .background) ?? background
        waterLock = try c.decodeIfPresent(Bool.self, forKey: .waterLock) ?? waterLock
        waterSensor = try c.decodeIfPresent(Bool.self, forKey: .waterSensor) ?? waterSensor
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? haptics
        coldReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .coldReminderEnabled) ?? coldReminderEnabled
        coldReminderMinutes = try c.decodeIfPresent(Int.self, forKey: .coldReminderMinutes) ?? coldReminderMinutes
        showTechnique = try c.decodeIfPresent(Bool.self, forKey: .showTechnique) ?? showTechnique
        showHeart = try c.decodeIfPresent(Bool.self, forKey: .showHeart) ?? showHeart
        showEnvironment = try c.decodeIfPresent(Bool.self, forKey: .showEnvironment) ?? showEnvironment
        showNextPage = try c.decodeIfPresent(Bool.self, forKey: .showNextPage) ?? showNextPage
        showPausePage = try c.decodeIfPresent(Bool.self, forKey: .showPausePage) ?? showPausePage
        showDrillPage = try c.decodeIfPresent(Bool.self, forKey: .showDrillPage) ?? showDrillPage
        autoHideWithAction = try c.decodeIfPresent(Bool.self, forKey: .autoHideWithAction) ?? autoHideWithAction
    }
}

/// Effort perçu, même échelle que l'app Exercice d'Apple (0 à 10), utilisé par la Charge d'entraînement.
enum EffortScale {
    static func label(_ value: Int) -> String {
        switch value {
        case ...0: return "Aucun"
        case 1...3: return "Facile"
        case 4...6: return "Modéré"
        case 7...8: return "Difficile"
        default: return "À fond"
        }
    }
}

/// Pages de la séance, dans l'ordre de la couronne.
enum LivePage: String, CaseIterable {
    case main, technique, heart, environment, next, pause, drill, end
    static func visible(settings: SwimSettings, startedFromAction: Bool, cold: Bool = false) -> [LivePage] {
        let actionCovers = startedFromAction && settings.autoHideWithAction
        var pages: [LivePage] = [.main]
        // Eau froide : température et rappel juste après l'écran principal, toujours affichés.
        if cold { pages.append(.environment) }
        if settings.showTechnique { pages.append(.technique) }
        if settings.showHeart { pages.append(.heart) }
        if settings.showEnvironment && !cold { pages.append(.environment) }
        if settings.showNextPage && !actionCovers { pages.append(.next) }
        if settings.showPausePage && !actionCovers { pages.append(.pause) }
        if settings.showDrillPage { pages.append(.drill) }
        pages.append(.end)
        return pages
    }
}

struct SwimSplit: Codable, Identifiable {
    var id = UUID()
    var title: String
    var kind: BlockKind
    var seconds: Double
    var measuredMeters: Double
    var manualMeters: Double?
    var targetMeters: Int?
    /// Champs ajoutés en 0.3 : optionnels pour relire les séances déjà enregistrées.
    var startElapsed: Double?
    var exercise: Int?
    /// Temps de nage réel (longueurs détectées) et repos dans ce segment.
    var swimSeconds: Double?
    var restSeconds: Double?
    var lengths: Int?
    var stroke: String?
    var meters: Double { manualMeters ?? measuredMeters }
    /// Allure sur le temps de nage réel quand la détection est disponible, sinon sur le temps total du segment.
    var pace: Double? {
        let time = swimSeconds.flatMap { $0 > 0 ? $0 : nil } ?? seconds
        return kind == .swim && meters > 0 && time > 0 ? time * 100 / meters : nil
    }
    var paceIsDetected: Bool { (swimSeconds ?? 0) > 0 }
}

struct RoutePoint: Codable {
    var latitude: Double
    var longitude: Double
    var altitude: Double
    var accuracy: Double
    var date: Date
}

struct TemperatureSample: Codable {
    var celsius: Double
    var uncertainty: Double
    var date: Date
}

struct SwimRecord: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var endDate: Date
    var mode: SwimMode
    var planName: String?
    var measuredMeters: Double?
    var correctedMeters: Double?
    var duration: Double
    var meanHeartRate: Double?
    var maxHeartRate: Double?
    var energy: Double?
    var strokeCount: Double?
    var temperatures: [TemperatureSample]
    var splits: [SwimSplit]
    var route: [RoutePoint]
    var healthKitID: UUID?
    var healthSaved = false
    var healthSaveError: String?
    var routeSaveError: String?
    var feeling: Int?
    /// Effort 0–10 saisi en fin de séance, écrit dans Santé et relié à l'entraînement.
    var effort: Int?
    var effortSaveError: String?
    /// Séance lancée depuis la tuile « Eau froide ».
    var cold: Bool?
    var meters: Double? { correctedMeters ?? measuredMeters }
    var swimPace: Double? {
        let eligible = splits.filter { $0.kind == .swim && $0.measuredMeters > 0 }
        let distance = eligible.reduce(0) { $0 + $1.measuredMeters }
        return distance > 0 ? eligible.reduce(0) { $0 + $1.seconds } * 100 / distance : nil
    }
}

enum SwimFormat {
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "—" }
        let t = max(0, Int(seconds.rounded(.down)))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
    static func pace(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "—" }
        return time(seconds.rounded())
    }
    static func meters(_ meters: Double?) -> String {
        guard let meters, meters.isFinite else { return "—" }
        return Int(max(0, meters).rounded()).formatted(.number.locale(Locale(identifier: "fr_FR")))
    }
    static func number(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(Int(value.rounded()))
    }
}
