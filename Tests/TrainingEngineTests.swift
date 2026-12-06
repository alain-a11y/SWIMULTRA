import XCTest
@testable import SwimUltraCore

final class TrainingEngineTests: XCTestCase {
    func testSendOffSubtractsSwimTimeAndPreservesScheduledDeparture() {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 3, restSeconds: 100)]))
        e.mark(elapsed: 83, distance: 100)
        XCTAssertEqual(e.remainingRest(at: 83), 17)
        XCTAssertFalse(e.tick(elapsed: 99, distance: 100))
        XCTAssertTrue(e.tick(elapsed: 103, distance: 100))
        XCTAssertEqual(e.splitSeconds(at: 103), 3)
        XCTAssertEqual(e.current?.repetition, 2)
    }
    func testSlowRepetitionStartsNextImmediately() {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 2, restSeconds: 100)]))
        e.mark(elapsed: 112, distance: 100)
        XCTAssertEqual(e.phase, .swimming)
        XCTAssertEqual(e.current?.repetition, 2)
        XCTAssertEqual(e.splitSeconds(at: 112), 0)
    }
    func testFixedRestDoesNotEnterSwimmingTime() {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 2, restRule: .fixed, restSeconds: 20)]))
        e.mark(elapsed: 83, distance: 100)
        XCTAssertEqual(e.remainingRest(at: 83), 20)
        _ = e.tick(elapsed: 103, distance: 100)
        e.mark(elapsed: 185, distance: 200)
        XCTAssertEqual(e.splits.map(\.seconds), [83, 82])
        XCTAssertEqual(e.phase, .complete)
        XCTAssertNil(e.restDeadline)
    }
    func testWarmupMainCooldownAllRun() {
        let blocks = [SwimBlock(title: "Warm", repetitions: 1, distance: 400, restSeconds: 0), SwimBlock(repetitions: 2, restRule: .fixed, restSeconds: 10), SwimBlock(title: "Cool", repetitions: 1, distance: 200, restSeconds: 0)]
        var e = TrainingEngine(plan: SwimPlan(blocks: blocks))
        e.mark(elapsed: 400, distance: 400)
        XCTAssertEqual(e.current?.block.distance, 100)
        e.mark(elapsed: 480, distance: 500)
        e.skipRest(elapsed: 485, distance: 500)
        e.mark(elapsed: 565, distance: 600)
        XCTAssertEqual(e.current?.block.title, "Cool")
        e.mark(elapsed: 765, distance: 800)
        XCTAssertEqual(e.splits.count, 4)
        XCTAssertEqual(e.phase, .complete)
    }
    func testDrillReplacesMeasuredDistanceWithoutDoubleCounting() {
        var e = TrainingEngine()
        e.beginFreeDrill(elapsed: 80, distance: 100)
        e.mark(elapsed: 140, distance: 125, manualMeters: 100)
        XCTAssertEqual(e.correction, 75)
        XCTAssertNil(e.splits.last?.pace)
        XCTAssertEqual(e.splits.last?.meters, 100)
        XCTAssertEqual(e.splitMeters(at: 150), 25)
    }
    func testPauseDoesNotConsumeRestWhenElapsedClockStops() {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 2)]))
        e.mark(elapsed: 80, distance: 100)
        for _ in 0..<120 { XCTAssertFalse(e.tick(elapsed: 90, distance: 100)) }
        XCTAssertEqual(e.remainingRest(at: 90), 10)
    }
    func testCheckpointRoundTripKeepsRestDeadline() throws {
        var e = TrainingEngine(plan: SwimPlan(blocks: [SwimBlock(repetitions: 2)]))
        e.mark(elapsed: 83, distance: 100)
        let restored = try JSONDecoder().decode(TrainingEngine.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(restored.remainingRest(at: 90), 10)
        XCTAssertEqual(restored.splits.count, 1)
    }
    func testInvalidMeasurementsNeverProduceNonFiniteDisplay() {
        XCTAssertEqual(SwimFormat.pace(nil), "—")
        XCTAssertEqual(SwimFormat.pace(.infinity), "—")
        XCTAssertEqual(SwimFormat.time(3661), "1:01:01")
    }
}
