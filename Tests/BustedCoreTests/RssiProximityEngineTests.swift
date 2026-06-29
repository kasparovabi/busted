import XCTest
@testable import BustedCore

final class RssiProximityEngineTests: XCTestCase {
    // Box to capture callback invocation counts from a @Sendable closure.
    final class Box: @unchecked Sendable { var count = 0 }

    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func makeSUT(config: ProximityConfig = .default)
        -> (engine: RssiProximityEngine, present: Box, absent: Box) {
        let present = Box()
        let absent = Box()
        let engine = RssiProximityEngine(
            config: config,
            onPresent: { present.count += 1 },
            onAbsent: { absent.count += 1 }
        )
        return (engine, present, absent)
    }

    // Feed a constant RSSI for `count` samples, one per second starting at offset.
    @discardableResult
    private func feedConstant(_ engine: RssiProximityEngine, rssi: Double,
                              count: Int, startOffset: TimeInterval = 0,
                              step: TimeInterval = 1) -> TimeInterval {
        var offset = startOffset
        for _ in 0..<count {
            engine.feed(rssi: rssi, at: t0.addingTimeInterval(offset))
            offset += step
        }
        return offset
    }

    // MARK: cold start

    func test_coldStart_isAbsent_noEmit() {
        let (engine, present, absent) = makeSUT()
        XCTAssertEqual(engine.state, .absent)
        XCTAssertEqual(present.count, 0)
        XCTAssertEqual(absent.count, 0)
    }

    // MARK: Bug 2 guard — far phone never disarms

    func test_farPhone_neverCrossesEnter_staysAbsent() {
        let (engine, present, absent) = makeSUT()
        // Oscillate -85..-75, well below enter (-60), for 100 samples over 100s.
        var offset: TimeInterval = 0
        let pattern: [Double] = [-85, -80, -78, -82, -75, -84, -79, -83, -77, -81]
        for i in 0..<100 {
            engine.feed(rssi: pattern[i % pattern.count], at: t0.addingTimeInterval(offset))
            engine.tick(at: t0.addingTimeInterval(offset))
            offset += 1
        }
        XCTAssertEqual(engine.state, .absent)
        XCTAssertEqual(present.count, 0)
        XCTAssertEqual(absent.count, 0, "never emits onAbsent from the initial absent state")
    }

    // MARK: near sustained → present

    func test_nearSustained_transitionsToPresent_emitsOnce() {
        let (engine, present, _) = makeSUT()
        // -45 each second; needs >= presentConfirm (4s) AND >= 3 samples.
        feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(present.count, 1)
    }

    func test_nearSingleSpike_doesNotTransition() {
        let (engine, present, _) = makeSUT()
        // baseline far, one near spike, then far again
        engine.feed(rssi: -85, at: t0.addingTimeInterval(0))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(1))
        engine.feed(rssi: -85, at: t0.addingTimeInterval(2))
        engine.feed(rssi: -85, at: t0.addingTimeInterval(3))
        engine.feed(rssi: -85, at: t0.addingTimeInterval(4))
        XCTAssertEqual(engine.state, .absent)
        XCTAssertEqual(present.count, 0)
    }

    // MARK: sustained guard — needs min samples even if time elapsed

    func test_presentConfirm_requiresMinSamples() {
        let (engine, present, _) = makeSUT()
        // Two near samples 5s apart; time window satisfied but only 2 samples.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(0))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5))
        XCTAssertEqual(engine.state, .absent, "2 samples must not confirm even past confirm window")
        XCTAssertEqual(present.count, 0)
        // Third sample satisfies both conditions.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(6))
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(present.count, 1)
    }

    func test_presentConfirm_interrupted_restartsWindow() {
        let (engine, present, _) = makeSUT()
        engine.feed(rssi: -45, at: t0.addingTimeInterval(0))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(1))
        // A sub-enter interrupt. Filtered after two -45s is ~-45; one -120
        // pulls filtered to ~-74 (below enter), clearing the confirm window.
        engine.feed(rssi: -120, at: t0.addingTimeInterval(2))
        XCTAssertLessThan(engine.filteredRssi, -60, "interrupt drops filtered below enter")
        // Filtered must climb back above enter before the window restarts.
        // It crosses enter again at t=4 (per the Kalman climb from -74).
        engine.feed(rssi: -45, at: t0.addingTimeInterval(3))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(4))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5))
        XCTAssertEqual(engine.state, .absent, "restarted window not yet >= confirm")
        XCTAssertEqual(present.count, 0)
        // Window restarted at t=4; needs >= presentConfirm (4s) from there AND >= 3 samples.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(8))
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(present.count, 1)
    }

    // MARK: present → fade → weakSignal → absent

    func test_presentThenGradualFade_toWeakSignal_toAbsent_afterGrace() {
        let (engine, _, absent) = makeSUT()
        var offset = feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(engine.state, .present)
        // Drop well below exit → weakSignal. Feed enough to pull filtered under -78.
        for _ in 0..<10 {
            engine.feed(rssi: -95, at: t0.addingTimeInterval(offset))
            offset += 1
        }
        XCTAssertEqual(engine.state, .weakSignal)
        XCTAssertEqual(absent.count, 0)
        // Tick 25s past graceStart → absent.
        engine.tick(at: t0.addingTimeInterval(offset + 25))
        XCTAssertEqual(engine.state, .absent)
        XCTAssertEqual(absent.count, 1)
    }

    func test_boundaryNoise_noYoYo() {
        let (engine, present, absent) = makeSUT()
        // Oscillate around enter (-62/-58) without crossing exit; build to present.
        var offset: TimeInterval = 0
        // First get to present with clear near values.
        offset = feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(present.count, 1)
        // Now jitter just around enter; never below exit (-78), so no weakSignal→absent emits.
        let jitter: [Double] = [-58, -62, -59, -61, -57, -63]
        for i in 0..<24 {
            engine.feed(rssi: jitter[i % jitter.count], at: t0.addingTimeInterval(offset))
            engine.tick(at: t0.addingTimeInterval(offset))
            offset += 1
        }
        // No additional onPresent emits, no onAbsent emits.
        XCTAssertEqual(present.count, 1)
        XCTAssertEqual(absent.count, 0)
    }

    func test_weakSignalRecovery_backToPresent_noAbsent() {
        let (engine, present, absent) = makeSUT()
        var offset = feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(engine.state, .present)
        // Drop to weakSignal.
        for _ in 0..<10 {
            engine.feed(rssi: -95, at: t0.addingTimeInterval(offset))
            offset += 1
        }
        XCTAssertEqual(engine.state, .weakSignal)
        // Recover before grace expires: feed near again, sustained.
        feedConstant(engine, rssi: -45, count: 8, startOffset: offset)
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(absent.count, 0)
        XCTAssertEqual(present.count, 2)
    }

    // MARK: Bug 1 guard — stack drop uses double grace

    func test_stackDrop_fromPresent_usesDoubleGrace() {
        let (engine, _, absent) = makeSUT()
        feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(engine.state, .present)
        // No feed at all; only ticks. lastSampleAt is t0+5 (6th sample at offset 5).
        // At 25s of silence → STACK-DROP to weakSignal, NOT absent.
        engine.tick(at: t0.addingTimeInterval(5 + 25))
        XCTAssertEqual(engine.state, .weakSignal)
        XCTAssertEqual(absent.count, 0)
        // Now the weakSignal grace must run another full 25s from its start.
        engine.tick(at: t0.addingTimeInterval(5 + 25 + 24))
        XCTAssertEqual(engine.state, .weakSignal, "still inside second grace")
        XCTAssertEqual(absent.count, 0)
        engine.tick(at: t0.addingTimeInterval(5 + 25 + 25))
        XCTAssertEqual(engine.state, .absent)
        XCTAssertEqual(absent.count, 1)
    }

    func test_stackDrop_thenRecovery_noAbsent() {
        let (engine, _, absent) = makeSUT()
        feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(engine.state, .present)
        // Silent 12s (less than grace), tick.
        engine.tick(at: t0.addingTimeInterval(5 + 12))
        XCTAssertEqual(engine.state, .present)
        // Then a near feed arrives.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5 + 13))
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(absent.count, 0)
    }

    // Regression: after a stack-drop to weakSignal, a SINGLE near sample must
    // not bypass the sustained-confirm guard (stale firstAboveEnterAt/count
    // would otherwise re-present instantly).
    func test_stackDropToWeakSignal_thenSingleNearFeed_requiresSustainedConfirm() {
        let (engine, present, _) = makeSUT()
        feedConstant(engine, rssi: -45, count: 6)            // present, lastSample t0+5
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(present.count, 1)
        // 25s of silence → STACK-DROP to weakSignal.
        engine.tick(at: t0.addingTimeInterval(5 + 25))
        XCTAssertEqual(engine.state, .weakSignal)
        // A single near sample must NOT immediately re-present.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5 + 26))
        XCTAssertEqual(engine.state, .weakSignal, "one sample cannot bypass sustained confirm after a stack-drop")
        XCTAssertEqual(present.count, 1, "no second disarm from a single post-stack-drop sample")
        // Sustained near re-earns presence (>= 4s + >= 3 samples from the fresh window).
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5 + 27))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5 + 28))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(5 + 30))
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(present.count, 2)
    }

    // Hysteresis: a present phone whose filtered signal dips into the band
    // (exit <= f < enter) STAYS present and never arms — only a drop below exit
    // begins the weakSignal/arm path.
    func test_presentStaysPresentInHysteresisBand_noArm() {
        let (engine, present, absent) = makeSUT()
        var offset = feedConstant(engine, rssi: -45, count: 6)
        XCTAssertEqual(engine.state, .present)
        // Hold filtered firmly inside the band (~-70, between exit -78 and enter
        // -60) for a long time, ticking every second. Must stay present, no arm.
        for _ in 0..<40 {
            engine.feed(rssi: -70, at: t0.addingTimeInterval(offset))
            engine.tick(at: t0.addingTimeInterval(offset))
            offset += 1
        }
        XCTAssertEqual(engine.state, .present, "band is sticky: present holds")
        XCTAssertEqual(absent.count, 0, "no spurious arm while phone sits in the band")
        XCTAssertEqual(present.count, 1)
    }

    // MARK: Kalman behaviour

    func test_kalman_smoothsSingleSpike() {
        let (engine, _, _) = makeSUT()
        // Establish -45 baseline.
        feedConstant(engine, rssi: -45, count: 5)
        XCTAssertEqual(engine.filteredRssi, -45, accuracy: 0.5)
        // One -95 spike must not drag filtered below -70.
        engine.feed(rssi: -95, at: t0.addingTimeInterval(5))
        XCTAssertGreaterThan(engine.filteredRssi, -70)
    }

    func test_kalmanReset_onAbsent() {
        let (engine, _, _) = makeSUT()
        // Drive to absent via fade.
        var offset = feedConstant(engine, rssi: -45, count: 6)
        for _ in 0..<10 {
            engine.feed(rssi: -95, at: t0.addingTimeInterval(offset))
            offset += 1
        }
        engine.tick(at: t0.addingTimeInterval(offset + 25))
        XCTAssertEqual(engine.state, .absent)
        // First feed after absent must re-seed: filtered jumps to ~-45, not a slow climb.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(offset + 26))
        XCTAssertEqual(engine.filteredRssi, -45, accuracy: 0.5)
    }

    // MARK: transition emit semantics

    func test_onPresent_calledExactlyOncePerTransition() {
        let (engine, present, _) = makeSUT()
        feedConstant(engine, rssi: -45, count: 10)
        // Many near samples after reaching present must not re-emit.
        XCTAssertEqual(present.count, 1)
    }

    // MARK: inclusive boundaries

    func test_presentConfirmSeconds_inclusiveBoundary() {
        // Confirm fires at exactly presentConfirmSeconds elapsed (>=), with >=3 samples.
        let (engine, present, _) = makeSUT()
        // Samples at t=0,2,4 → elapsed exactly 4s on the 3rd, 3 samples.
        engine.feed(rssi: -45, at: t0.addingTimeInterval(0))
        engine.feed(rssi: -45, at: t0.addingTimeInterval(2))
        XCTAssertEqual(present.count, 0)
        engine.feed(rssi: -45, at: t0.addingTimeInterval(4))
        XCTAssertEqual(engine.state, .present)
        XCTAssertEqual(present.count, 1)
    }

    func test_absentGraceSeconds_inclusiveBoundary() {
        let (engine, _, absent) = makeSUT()
        feedConstant(engine, rssi: -45, count: 6)
        // Drive filtered clearly below exit with strong samples; the loop exits
        // exactly when state first becomes weakSignal, so graceStart is the date
        // of that entry feed — a deterministic, tight boundary reference.
        var offset: TimeInterval = 6
        while engine.state == .present {
            engine.feed(rssi: -120, at: t0.addingTimeInterval(offset))
            offset += 1
        }
        XCTAssertEqual(engine.state, .weakSignal)
        let graceStart = offset - 1
        // One second BEFORE expiry → still weakSignal (no arm yet).
        engine.tick(at: t0.addingTimeInterval(graceStart + 24))
        XCTAssertEqual(engine.state, .weakSignal)
        XCTAssertEqual(absent.count, 0)
        // Exactly AT graceStart + 25 → absent (>= comparison).
        engine.tick(at: t0.addingTimeInterval(graceStart + 25))
        XCTAssertEqual(engine.state, .absent)
        XCTAssertEqual(absent.count, 1)
    }
}
