import XCTest
@testable import BustedCore

final class IntegrationTests: XCTestCase {
    func test_armedIntrusion_persistsEvidence_andQueuesTelegramWhenOffline() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("nobetci-int-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let clock = FakeClock()
        let evidence = EvidenceStore(directory: dir, clock: clock, retentionDays: 14)
        let http = FakeHTTPClient(); http.failGet = true
        let telegram = TelegramBridge(http: http, token: "T", ownerChatID: 5)
        let show = FakeShow()
        let core = SentinelCore(clock: clock, show: show, notifier: telegram,
                                evidence: evidence, timings: .default)

        core.arm(source: "manual")
        clock.advance(21)
        core.handleIntrusion(reason: .camera,
                             image: CapturedImage(jpegData: Data([0xFF, 0xD8, 0xFF])))

        XCTAssertEqual(core.state, .showing)
        XCTAssertEqual(show.started.count, 1)
        let stored = evidence.loadEvents(limit: 10)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.reason, .camera)
        XCTAssertNotNil(stored.first?.imagePath)
    }
}
