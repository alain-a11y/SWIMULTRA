import Foundation

/// Temps de nage réel vs repos sur une fenêtre (exercice, répétition).
struct ActivityStats: Codable, Equatable {
    var swimSeconds: Double
    var restSeconds: Double
    var lengths: Int
    var stroke: String?
    static let zero = ActivityStats(swimSeconds: 0, restSeconds: 0, lengths: 0, stroke: nil)
}

/// Période où le nageur avance. Temps exprimés en secondes de séance (pauses exclues).
struct MovementInterval: Codable, Equatable {
    var start: Double
    var end: Double
    var meters: Double
    var stroke: String?
    /// true : longueur détectée par la montre (bassin). false : déduite de la progression de distance (eau libre).
    var fromLap: Bool
    var duration: Double { max(0, end - start) }
}

/// Détection d'activité : sépare la nage du repos.
/// - Bassin : chaque longueur détectée par watchOS (événement HealthKit `.lap`, avec début et fin) est du temps de nage ;
///   les trous entre longueurs (mur, repos) sont du repos.
/// - Eau libre (ou bassin sans longueurs remontées) : nage tant que la distance progresse ;
///   au-delà de `openWaterRestThreshold` sans progression, c'est du repos.
/// Struct pure, sans HealthKit, pour être testée hors montre.
struct ActivityTracker: Codable {
    private(set) var intervals: [MovementInterval] = []
    private(set) var hasLaps = false
    private var lastProgressTime = 0.0
    private var lastProgressMeters = 0.0
    /// Cumul des mouvements HealthKit, horodaté en secondes de séance.
    private(set) var strokeMarks: [StrokeMark] = []
    struct StrokeMark: Codable, Equatable { var elapsed: Double; var total: Double }
    static let openWaterRestThreshold = 45.0

    init() {}

    mutating func addLap(start: Double, end: Double, meters: Double, stroke: String?) {
        guard start.isFinite, end.isFinite, end > start, end - start < 900 else { return }
        if intervals.contains(where: { $0.fromLap && abs($0.start - start) < 0.5 && abs($0.end - end) < 0.5 }) { return }
        if !hasLaps {
            // Les longueurs sont plus précises que la progression de distance : on remplace l'estimation.
            intervals.removeAll { !$0.fromLap }
            hasLaps = true
        }
        intervals.append(MovementInterval(start: start, end: end, meters: meters, stroke: stroke, fromLap: true))
        intervals.sort { $0.start < $1.start }
    }

    /// À appeler à chaque nouveau cumul de distance HealthKit. Ignoré dès que des longueurs sont remontées.
    mutating func observeDistance(elapsed: Double, meters: Double) {
        guard !hasLaps, elapsed.isFinite, meters.isFinite, meters > lastProgressMeters + 0.5, elapsed > lastProgressTime else { return }
        let gap = elapsed - lastProgressTime
        let start = gap <= Self.openWaterRestThreshold ? lastProgressTime : elapsed - Self.openWaterRestThreshold
        intervals.append(MovementInterval(start: start, end: elapsed, meters: meters - lastProgressMeters, stroke: nil, fromLap: false))
        lastProgressTime = elapsed
        lastProgressMeters = meters
    }

    mutating func observeStrokes(elapsed: Double, total: Double) {
        guard elapsed.isFinite, total.isFinite, total > (strokeMarks.last?.total ?? 0) else { return }
        strokeMarks.append(StrokeMark(elapsed: elapsed, total: total))
    }
    /// Cumul de mouvements à un instant (dernier cumul connu à cet instant).
    func strokeTotal(at time: Double) -> Double { strokeMarks.last(where: { $0.elapsed <= time + 0.5 })?.total ?? 0 }
    func strokes(from: Double, to: Double) -> Double { max(0, strokeTotal(at: to) - strokeTotal(at: from)) }

    /// SWOLF moyen : temps par longueur + mouvements par longueur (bassin uniquement).
    static func swolf(swimSeconds: Double, strokes: Double, lengths: Int) -> Double? {
        guard lengths > 0, swimSeconds > 0, strokes > 0 else { return nil }
        return (swimSeconds + strokes) / Double(lengths)
    }

    /// Durée médiane des dernières longueurs : sert à décider si une période non encore remontée est de la nage.
    var typicalDuration: Double {
        let recent = intervals.suffix(4).map(\.duration).sorted()
        return recent.isEmpty ? 60 : recent[recent.count / 2]
    }
    /// Au-delà de ce délai sans longueur ni progression, on considère que le nageur est au repos.
    var grace: Double { hasLaps ? min(120, max(20, typicalDuration * 1.5)) : Self.openWaterRestThreshold }

    private func lastMovementEnd(from: Double, to: Double) -> Double {
        max(from, intervals.last(where: { $0.end <= to + 0.5 })?.end ?? from)
    }

    func isSwimming(at time: Double, since from: Double) -> Bool {
        time - lastMovementEnd(from: from, to: time) <= grace
    }

    /// Repos en cours (secondes) ou nil si le nageur est en train de nager.
    func currentRest(at time: Double, since from: Double) -> Double? {
        let open = time - lastMovementEnd(from: from, to: time)
        return open > grace ? open : nil
    }

    func stats(from: Double, to: Double) -> ActivityStats {
        guard to > from else { return .zero }
        var swim = 0.0
        var lengths = 0
        var strokes: [String: Int] = [:]
        for interval in intervals where interval.end > from && interval.start < to {
            swim += min(interval.end, to) - max(interval.start, from)
            if interval.fromLap && interval.end <= to + 0.5 {
                lengths += 1
                if let stroke = interval.stroke { strokes[stroke, default: 0] += 1 }
            }
        }
        // Longueur en cours, pas encore remontée par la montre.
        let open = to - lastMovementEnd(from: from, to: to)
        if open > 0 && open <= grace { swim += open }
        swim = min(max(0, swim), to - from)
        return ActivityStats(swimSeconds: swim, restSeconds: (to - from) - swim, lengths: lengths, stroke: strokes.max { $0.value < $1.value }?.key)
    }
}
