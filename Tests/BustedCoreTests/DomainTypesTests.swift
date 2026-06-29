import XCTest
@testable import BustedCore

final class DomainTypesTests: XCTestCase {
    func test_version_isSet() {
        XCTAssertEqual(BustedCore.version, "0.1.0")
    }

    func test_triggerReason_isCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(TriggerReason.camera)
        XCTAssertEqual(try JSONDecoder().decode(TriggerReason.self, from: data), .camera)
        XCTAssertEqual(TriggerReason.keyboard.rawValue, "keyboard")
    }

    func test_intrusionEvent_roundTrips() throws {
        let e = IntrusionEvent(timestamp: Date(timeIntervalSince1970: 100),
                               reason: .mouse,
                               imagePath: "shame/2026.jpg")
        let data = try JSONEncoder().encode(e)
        let decoded = try JSONDecoder().decode(IntrusionEvent.self, from: data)
        XCTAssertEqual(decoded, e)
    }

    func test_defaultTimings() {
        let t = SentinelTimings.default
        XCTAssertEqual(t.grace, 20)
        XCTAssertEqual(t.showDuration, 8)
        XCTAssertEqual(t.cooldown, 30)
    }
}
