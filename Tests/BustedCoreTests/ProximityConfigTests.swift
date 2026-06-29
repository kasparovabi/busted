import XCTest
@testable import BustedCore

final class ProximityConfigTests: XCTestCase {
    func test_default_hasExpectedValues() {
        let c = ProximityConfig.default
        XCTAssertEqual(c.enterThresholdDbm, -60)
        XCTAssertEqual(c.exitThresholdDbm, -78)
        XCTAssertEqual(c.absentGraceSeconds, 25)
        XCTAssertEqual(c.presentConfirmSeconds, 4)
        XCTAssertEqual(c.kalmanQ, 1.0)
        XCTAssertEqual(c.kalmanR, 9.0)
    }

    func test_isEquatable() {
        XCTAssertEqual(ProximityConfig.default, ProximityConfig.default)
        var other = ProximityConfig.default
        other.enterThresholdDbm = -55
        XCTAssertNotEqual(other, ProximityConfig.default)
    }

    func test_proximityState_rawValuesRoundTrip() {
        XCTAssertEqual(ProximityState(rawValue: "present"), .present)
        XCTAssertEqual(ProximityState(rawValue: "weakSignal"), .weakSignal)
        XCTAssertEqual(ProximityState(rawValue: "absent"), .absent)
        XCTAssertEqual(ProximityState.present.rawValue, "present")
        XCTAssertEqual(ProximityState.weakSignal.rawValue, "weakSignal")
        XCTAssertEqual(ProximityState.absent.rawValue, "absent")
    }
}
