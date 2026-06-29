import XCTest
@testable import BustedCore

final class EvidenceStoreTests: XCTestCase {
    private func tempDir() -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("nobetci-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func test_recordWithImage_writesJpeg_andReturnsRelativePath() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let clock = FakeClock(Date(timeIntervalSince1970: 1_700_000_000))
        let store = EvidenceStore(directory: dir, clock: clock, retentionDays: 14)

        let event = store.record(reason: .camera,
                                 image: CapturedImage(jpegData: Data([0xFF, 0xD8, 0xFF])),
                                 at: clock.now())

        XCTAssertNotNil(event.imagePath)
        let jpeg = dir.appendingPathComponent(event.imagePath!)
        XCTAssertTrue(FileManager.default.fileExists(atPath: jpeg.path))
        XCTAssertEqual(event.reason, .camera)
    }

    func test_recordWithoutImage_hasNilPath_butStillLogs() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = EvidenceStore(directory: dir, clock: FakeClock(), retentionDays: 14)
        let event = store.record(reason: .keyboard, image: nil, at: Date(timeIntervalSince1970: 1))
        XCTAssertNil(event.imagePath)
        let log = try String(contentsOf: dir.appendingPathComponent("events.jsonl"), encoding: .utf8)
        XCTAssertTrue(log.contains("\"reason\":\"keyboard\""))
    }

    func test_loadEvents_returnsNewestFirst() {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let clock = FakeClock(Date(timeIntervalSince1970: 1000))
        let store = EvidenceStore(directory: dir, clock: clock, retentionDays: 14)
        _ = store.record(reason: .mouse, image: nil, at: Date(timeIntervalSince1970: 1000))
        _ = store.record(reason: .camera, image: nil, at: Date(timeIntervalSince1970: 2000))
        let events = store.loadEvents(limit: 10)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events.first?.reason, .camera) // newest first
    }

    func test_purge_removesJpegsAndLogLinesOlderThanRetention() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let clock = FakeClock(Date(timeIntervalSince1970: 1_000_000))
        let store = EvidenceStore(directory: dir, clock: clock, retentionDays: 14)

        let old = store.record(reason: .camera,
                               image: CapturedImage(jpegData: Data([0x1])),
                               at: clock.now())
        clock.advance(15 * 24 * 3600) // 15 days later
        let fresh = store.record(reason: .mouse,
                                 image: CapturedImage(jpegData: Data([0x2])),
                                 at: clock.now())

        store.purgeExpired()

        XCTAssertFalse(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(old.imagePath!).path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(fresh.imagePath!).path))
        let events = store.loadEvents(limit: 99)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.reason, .mouse)
    }

    func test_purge_keepsEventExactlyAtCutoffBoundary() {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let clock = FakeClock(Date(timeIntervalSince1970: 2_000_000))
        let store = EvidenceStore(directory: dir, clock: clock, retentionDays: 14)
        let cutoff = clock.now().addingTimeInterval(-Double(14) * 24 * 3600)
        _ = store.record(reason: .power, image: nil, at: cutoff)
        store.purgeExpired()
        let events = store.loadEvents(limit: 99)
        XCTAssertEqual(events.count, 1) // exactly-at-cutoff kept (strict < cutoff)
        XCTAssertEqual(events.first?.reason, .power)
    }
}
