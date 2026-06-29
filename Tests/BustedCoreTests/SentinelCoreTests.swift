import XCTest
@testable import BustedCore

final class SentinelCoreTests: XCTestCase {
    private func makeSUT(timings: SentinelTimings = .default)
        -> (SentinelCore, FakeClock, FakeShow, FakeNotifier, FakeEvidence) {
        let clock = FakeClock()
        let show = FakeShow()
        let notifier = FakeNotifier()
        let evidence = FakeEvidence()
        let core = SentinelCore(clock: clock, show: show, notifier: notifier,
                                evidence: evidence, timings: timings)
        return (core, clock, show, notifier, evidence)
    }

    func test_startsDisarmed() {
        let (core, _, _, _, _) = makeSUT()
        XCTAssertEqual(core.state, .disarmed)
    }

    func test_arm_movesToArmed_andNotifies() {
        let (core, _, _, notifier, _) = makeSUT()
        core.arm(source: "manual")
        XCTAssertEqual(core.state, .armed)
        XCTAssertEqual(notifier.texts.count, 1)
    }

    func test_intrusionDuringGrace_isIgnored() {
        let (core, clock, show, _, evidence) = makeSUT()
        core.arm(source: "manual")
        clock.advance(10) // still within 20s grace
        core.handleIntrusion(reason: .camera, image: nil)
        XCTAssertEqual(core.state, .armed)
        XCTAssertTrue(show.started.isEmpty)
        XCTAssertTrue(evidence.recorded.isEmpty)
    }

    func test_intrusionAfterGrace_triggersShowEvidenceAndNotify() {
        let (core, clock, show, notifier, evidence) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: CapturedImage(jpegData: Data([0xFF])))
        XCTAssertEqual(core.state, .showing)
        XCTAssertEqual(show.started.count, 1)
        XCTAssertEqual(evidence.recorded.count, 1)
        XCTAssertEqual(notifier.intrusions.count, 1)
        XCTAssertEqual(notifier.intrusions.first?.reason, .camera)
    }

    func test_intrusionWhileDisarmed_isIgnored() {
        let (core, _, show, _, _) = makeSUT()
        core.handleIntrusion(reason: .keyboard, image: nil)
        XCTAssertEqual(core.state, .disarmed)
        XCTAssertTrue(show.started.isEmpty)
    }

    func test_secondIntrusionDuringShow_appendsPhoto_noNewShow() {
        let (core, clock, show, _, evidence) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: nil)
        core.handleIntrusion(reason: .mouse, image: nil)
        XCTAssertEqual(show.started.count, 1)
        XCTAssertEqual(show.appended, 1)
        XCTAssertEqual(evidence.recorded.count, 2) // every event still recorded
    }

    func test_showEndsToCooldownThenArmed_viaTick() {
        let (core, clock, _, _, _) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: nil) // showing
        clock.advance(8); core.tick()                       // showDuration -> cooldown
        XCTAssertEqual(core.state, .cooldown)
        clock.advance(30); core.tick()                       // cooldown -> armed
        XCTAssertEqual(core.state, .armed)
    }

    func test_armedAgainAfterCooldown_hasFreshGrace() {
        let (core, clock, show, _, _) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: nil)
        clock.advance(8); core.tick()
        clock.advance(30); core.tick() // back to armed, re-armed at this time
        clock.advance(10)              // within fresh 20s grace
        core.handleIntrusion(reason: .camera, image: nil)
        XCTAssertEqual(core.state, .armed)
        XCTAssertEqual(show.started.count, 1) // no second show
    }

    func test_disarmFromAnyState_stopsShow() {
        let (core, clock, show, _, _) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: nil) // showing
        core.disarm(source: "manual")
        XCTAssertEqual(core.state, .disarmed)
        XCTAssertEqual(show.stopped, 1)
    }

    func test_armWhenAlreadyArmed_isNoop() {
        let (core, _, _, notifier, _) = makeSUT()
        core.arm(source: "manual")
        core.arm(source: "auto")
        XCTAssertEqual(core.state, .armed)
        XCTAssertEqual(notifier.texts.count, 1)
    }

    func test_intrusionAtExactGraceBoundary_triggers() {
        let (core, clock, show, _, _) = makeSUT()
        core.arm(source: "manual")
        clock.advance(20) // exactly == grace; guard uses >= so this triggers
        core.handleIntrusion(reason: .camera, image: nil)
        XCTAssertEqual(core.state, .showing)
        XCTAssertEqual(show.started.count, 1)
    }

    func test_disarmFromCooldown_stopsShowOnce() {
        let (core, clock, show, _, _) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: nil) // showing
        clock.advance(8); core.tick()                       // cooldown
        XCTAssertEqual(core.state, .cooldown)
        core.disarm(source: "manual")
        XCTAssertEqual(core.state, .disarmed)
        XCTAssertEqual(show.stopped, 1)
    }

    func test_disarmFromArmed_stopsShowIdempotently() {
        let (core, _, show, _, _) = makeSUT()
        core.arm(source: "manual")
        core.disarm(source: "manual")
        XCTAssertEqual(core.state, .disarmed)
        XCTAssertEqual(show.stopped, 1,
            "disarm always calls stopShow; ShowPresenter is idempotent")
    }

    func test_disarmWhenAlreadyDisarmed_doesNotNotify() {
        let (core, _, show, notifier, _) = makeSUT()
        core.disarm(source: "manual")
        XCTAssertEqual(core.state, .disarmed)
        XCTAssertTrue(notifier.texts.isEmpty,
            "a second disarm must not emit 'Busted disarmed' (notify guard)")
        XCTAssertEqual(show.stopped, 1,
            "stopShow is always called; ShowPresenter is idempotent")
    }

    func test_intrusionDuringCooldown_isDebounced() {
        let (core, clock, show, _, evidence) = makeSUT()
        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera, image: nil) // showing, started=1, evidence=1
        clock.advance(8); core.tick()                       // cooldown
        core.handleIntrusion(reason: .mouse, image: nil)    // debounced
        XCTAssertEqual(core.state, .cooldown)
        XCTAssertEqual(show.started.count, 1)
        XCTAssertEqual(show.appended, 1)
        XCTAssertEqual(evidence.recorded.count, 2)
    }

    func test_disarm_callsStopShow_evenAfterCycleReturnedToArmed() {
        let clock = FakeClock(Date(timeIntervalSince1970: 1_000_000))
        let show = FakeShow()
        let notifier = FakeNotifier()
        let evidence = FakeEvidence()
        let core = SentinelCore(
            clock: clock, show: show, notifier: notifier, evidence: evidence,
            timings: SentinelTimings(grace: 1, showDuration: 1, cooldown: 1))

        core.arm(source: "test")
        clock.advance(2)                                  // grace elapsed
        core.handleIntrusion(reason: .keyboard, image: nil)
        XCTAssertEqual(show.started.count, 1)
        XCTAssertEqual(core.state, .showing)

        clock.advance(2); core.tick()                     // showing → cooldown
        XCTAssertEqual(core.state, .cooldown)
        clock.advance(2); core.tick()                     // cooldown → armed
        XCTAssertEqual(core.state, .armed)
        XCTAssertEqual(show.stopped, 0, "tick does not call stopShow (by design)")

        core.disarm(source: "test")
        XCTAssertEqual(show.stopped, 1,
            "stopShow must fire even when disarm is called from armed")
        XCTAssertEqual(core.state, .disarmed)
    }
}
