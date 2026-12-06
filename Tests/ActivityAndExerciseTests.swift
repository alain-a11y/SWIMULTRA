import XCTest
@testable import SwimUltraCore

final class ActivityTrackerTests: XCTestCase {
    /// 4 longueurs de 25 m en 22 s, 15 s de repos au mur, puis 4 longueurs.
    private func poolSet() -> ActivityTracker {
        var t = ActivityTracker()
        var clock = 0.0
        for _ in 0..<4 { t.addLap(start: clock, end: clock + 22, meters: 25, stroke: "Crawl"); clock += 22 }
        clock += 15
        for _ in 0..<4 { t.addLap(start: clock, end: clock + 22, meters: 25, stroke: "Crawl"); clock += 22 }
        return t
    }
    func testLapsSeparateSwimFromRest() {
        let s = poolSet().stats(from: 0, to: 191)
        XCTAssertEqual(s.swimSeconds, 176, accuracy: 0.01)
        XCTAssertEqual(s.restSeconds, 15, accuracy: 0.01)
        XCTAssertEqual(s.lengths, 8)
        XCTAssertEqual(s.stroke, "Crawl")
    }
    func testRealPaceExcludesRest() {
        // 200 m en 176 s de nage réelle → 1:28 /100 m, pas 1:35.5 (temps total).
        let s = poolSet().stats(from: 0, to: 191)
        XCTAssertEqual(s.swimSeconds * 100 / 200, 88, accuracy: 0.01)
    }
    func testLengthInProgressCountsAsSwimThenLongStopIsRest() {
        let t = poolSet()
        XCTAssertNil(t.currentRest(at: 201, since: 0))          // 10 s après la dernière longueur : longueur en cours
        XCTAssertEqual(t.stats(from: 0, to: 201).swimSeconds, 186, accuracy: 0.01)
        XCTAssertEqual(t.currentRest(at: 241, since: 0) ?? 0, 50, accuracy: 0.01) // 50 s sans longueur : repos
        XCTAssertEqual(t.stats(from: 0, to: 241).restSeconds, 65, accuracy: 0.01)
    }
    func testDuplicateLapEventsAreIgnored() {
        var t = ActivityTracker()
        t.addLap(start: 0, end: 22, meters: 25, stroke: nil)
        t.addLap(start: 0.2, end: 22.1, meters: 25, stroke: nil)
        XCTAssertEqual(t.intervals.count, 1)
    }
    func testOpenWaterUsesDistanceProgression() {
        var t = ActivityTracker()
        for second in stride(from: 10.0, through: 300, by: 10) { t.observeDistance(elapsed: second, meters: second * 1.2) }
        // arrêt 120 s (pas de progression), puis reprise
        t.observeDistance(elapsed: 430, meters: 372)
        let s = t.stats(from: 0, to: 430)
        XCTAssertEqual(s.swimSeconds, 345, accuracy: 0.01) // 300 s + 45 s attribuées à la reprise
        XCTAssertEqual(s.restSeconds, 85, accuracy: 0.01)
    }
    func testLapsReplaceDistanceEstimate() {
        var t = ActivityTracker()
        t.observeDistance(elapsed: 30, meters: 25)
        t.addLap(start: 0, end: 22, meters: 25, stroke: nil)
        XCTAssertTrue(t.intervals.allSatisfy(\.fromLap))
        XCTAssertEqual(t.stats(from: 0, to: 22).swimSeconds, 22, accuracy: 0.01)
    }
    func testTrackerSurvivesCheckpoint() throws {
        let restored = try JSONDecoder().decode(ActivityTracker.self, from: JSONEncoder().encode(poolSet()))
        XCTAssertEqual(restored.stats(from: 0, to: 191), poolSet().stats(from: 0, to: 191))
    }
}

final class ExerciseTests: XCTestCase {
    func testFreeSessionActionClosesExerciseWithRealTimes() {
        var e = TrainingEngine()
        e.mark(elapsed: 191, distance: 200, activity: ActivityStats(swimSeconds: 176, restSeconds: 15, lengths: 8, stroke: "Crawl"))
        XCTAssertEqual(e.splits.count, 1)
        XCTAssertEqual(e.splits[0].exercise, 1)
        XCTAssertEqual(e.splits[0].pace ?? 0, 88, accuracy: 0.01)
        XCTAssertTrue(e.isFreeRest, "fin d'exercice → repos")
        XCTAssertEqual(e.freeRestSeconds(at: 221), 30)
        e.skipRest(elapsed: 221, distance: 200)    // même bouton : exercice suivant
        XCTAssertFalse(e.isFreeRest)
        XCTAssertEqual(e.exerciseNumber, 2)
        XCTAssertEqual(e.exerciseSeconds(at: 250), 29, "le repos n'entre pas dans l'exercice suivant")
        XCTAssertEqual(e.exerciseMeters(at: 250), 50)
    }
    func testFirstDetectedLengthRestartsRetroactively() {
        var e = TrainingEngine()
        e.mark(elapsed: 191, distance: 200)
        XCTAssertFalse(e.autoResume(at: 150), "une longueur antérieure au repos ne relance rien")
        XCTAssertTrue(e.autoResume(at: 230))      // repart sans appui à 230 s, longueur remontée plus tard
        XCTAssertEqual(e.exerciseNumber, 2)
        XCTAssertEqual(e.exerciseSeconds(at: 260), 30)
        XCTAssertEqual(e.exerciseMeters(at: 225), 25)
        XCTAssertFalse(e.autoResume(at: 255), "déjà reparti")
    }
    func testDrillEndGoesToRestInFreeSession() {
        var e = TrainingEngine()
        e.mark(elapsed: 100, distance: 100)                 // exo 1 → repos
        e.beginFreeDrill(elapsed: 130, distance: 100)       // drill depuis le repos
        XCTAssertEqual(e.exerciseNumber, 2)
        e.mark(elapsed: 190, distance: 150, manualMeters: 50)
        XCTAssertTrue(e.isFreeRest)
        XCTAssertEqual(e.splits.last?.seconds, 60)
        XCTAssertEqual(e.splits.map(\.exercise), [1, 2])
    }
    func testFinishDuringFreeRestAddsNoEmptySplit() {
        var e = TrainingEngine()
        e.mark(elapsed: 100, distance: 100)
        e.finish(elapsed: 160, distance: 100)
        XCTAssertEqual(e.splits.count, 1)
    }
    func testNextExerciseSkipsRemainingRepetitions() {
        let blocks = [SwimBlock(title: "8×100", repetitions: 8, restRule: .fixed, restSeconds: 20), SwimBlock(title: "Cool", repetitions: 1, distance: 200, restSeconds: 0)]
        var e = TrainingEngine(plan: SwimPlan(blocks: blocks))
        e.mark(elapsed: 90, distance: 100)
        e.skipRest(elapsed: 100, distance: 100)
        e.nextExercise(elapsed: 150, distance: 160)
        XCTAssertEqual(e.current?.block.title, "Cool")
        XCTAssertEqual(e.phase, .swimming)
        XCTAssertEqual(e.splits.count, 2)
        XCTAssertEqual(e.exerciseNumber, 2)
        XCTAssertEqual(e.exerciseSeconds(at: 160), 10)
    }
    func testBlockChangeStartsNewExercise() {
        let blocks = [SwimBlock(title: "Warm", repetitions: 1, distance: 400, restSeconds: 0), SwimBlock(repetitions: 2, restRule: .fixed, restSeconds: 10)]
        var e = TrainingEngine(plan: SwimPlan(blocks: blocks))
        e.mark(elapsed: 400, distance: 400)
        XCTAssertEqual(e.exerciseNumber, 2)
        e.mark(elapsed: 480, distance: 500)
        XCTAssertEqual(e.exerciseNumber, 2, "le repos et la répétition suivante restent dans le même exercice")
        XCTAssertEqual(e.exerciseSeconds(at: 490), 90)
    }
    func testDrillDuringProgramMeasuresTimeAndTakesDistance() {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 3, restRule: .fixed, restSeconds: 30)]))
        e.mark(elapsed: 90, distance: 100)           // rép. 1 → repos
        e.beginFreeDrill(elapsed: 100, distance: 100) // drill pendant le repos
        XCTAssertTrue(e.isDrill)
        XCTAssertEqual(e.current?.repetition, 2)
        e.mark(elapsed: 160, distance: 125, manualMeters: 50)
        XCTAssertFalse(e.isDrill)
        XCTAssertEqual(e.splits.last?.kind, .drill)
        XCTAssertEqual(e.splits.last?.seconds, 60)
        XCTAssertEqual(e.splits.last?.meters, 50)
        XCTAssertNil(e.splits.last?.pace)
        XCTAssertEqual(e.current?.repetition, 2, "le drill ne consomme pas de répétition")
        XCTAssertEqual(e.splitSeconds(at: 170), 10)
    }
    func testDrillAfterProgramCompletes() {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 1, restSeconds: 0)]))
        e.mark(elapsed: 90, distance: 100)
        XCTAssertEqual(e.phase, .complete)
        e.beginFreeDrill(elapsed: 120, distance: 100)
        e.mark(elapsed: 180, distance: 150, manualMeters: 100)
        XCTAssertEqual(e.splits.last?.kind, .drill)
        XCTAssertEqual(e.splits.last?.seconds, 60)
    }
    func testFinishClosesOpenDrill() {
        var e = TrainingEngine()
        e.beginFreeDrill(elapsed: 0, distance: 0)
        e.finish(elapsed: 45, distance: 50)
        XCTAssertEqual(e.splits.last?.kind, .drill)
        XCTAssertEqual(e.phase, .complete)
    }
    func testOldRecordsWithoutDetectionStillDecode() throws {
        let json = #"{"id":"9F1C7C9E-2A4B-4C5D-8E6F-1A2B3C4D5E6F","title":"8 × 100","kind":"swim","seconds":95,"measuredMeters":100}"#
        let split = try JSONDecoder().decode(SwimSplit.self, from: Data(json.utf8))
        XCTAssertNil(split.swimSeconds)
        XCTAssertEqual(split.pace, 95)
    }
}

final class V04Tests: XCTestCase {
    func testStrokesPerWindowAndSwolf() {
        var t = ActivityTracker()
        t.observeStrokes(elapsed: 22, total: 18)
        t.observeStrokes(elapsed: 44, total: 36)
        t.observeStrokes(elapsed: 120, total: 70)
        XCTAssertEqual(t.strokes(from: 0, to: 44), 36)
        XCTAssertEqual(t.strokes(from: 44, to: 130), 34)
        XCTAssertEqual(ActivityTracker.swolf(swimSeconds: 44, strokes: 36, lengths: 2) ?? 0, 40, accuracy: 0.01)
        XCTAssertNil(ActivityTracker.swolf(swimSeconds: 44, strokes: 36, lengths: 0))
    }
    func testOldSettingsStillDecodeWithNewPageOptions() throws {
        let json = #"{"defaultMode":"pool50","accent":"cyan","background":"black","waterLock":false,"waterSensor":true,"haptics":true,"coldReminderEnabled":true,"coldReminderMinutes":12}"#
        let s = try JSONDecoder().decode(SwimSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.defaultMode, .pool50)
        XCTAssertEqual(s.coldReminderMinutes, 12)
        XCTAssertTrue(s.showPausePage)
    }
    func testActionStartHidesNextAndPausePages() {
        let s = SwimSettings()
        XCTAssertEqual(LivePage.visible(settings: s, startedFromAction: false), [.main, .technique, .heart, .environment, .next, .pause, .drill, .end])
        XCTAssertEqual(LivePage.visible(settings: s, startedFromAction: true), [.main, .technique, .heart, .environment, .drill, .end])
        var off = s; off.showNextPage = false; off.showHeart = false
        XCTAssertEqual(LivePage.visible(settings: off, startedFromAction: false), [.main, .technique, .environment, .pause, .drill, .end])
    }
    func testEffortLabelsMatchAppleZones() {
        XCTAssertEqual(EffortScale.label(0), "Aucun")
        XCTAssertEqual(EffortScale.label(3), "Facile")
        XCTAssertEqual(EffortScale.label(6), "Modéré")
        XCTAssertEqual(EffortScale.label(8), "Difficile")
        XCTAssertEqual(EffortScale.label(10), "À fond")
    }
}

final class ColdTests: XCTestCase {
    func testColdSessionPutsWaterPageSecondEvenIfHidden() {
        var s = SwimSettings(); s.showEnvironment = false
        XCTAssertEqual(LivePage.visible(settings: s, startedFromAction: false, cold: true), [.main, .environment, .technique, .heart, .next, .pause, .drill, .end])
        XCTAssertFalse(LivePage.visible(settings: s, startedFromAction: false).contains(.environment))
    }
}
