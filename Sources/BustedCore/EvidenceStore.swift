import Foundation

/// Local-only evidence: one JPEG per event under the evidence directory and
/// one JSON line per event in events.jsonl. Auto-purges entries older than
/// `retentionDays` (spec §9). No network, no cloud.
public final class EvidenceStore: EvidenceRecording, @unchecked Sendable {
    private let directory: URL
    private let clock: Clock
    private let retentionDays: Int
    private let logURL: URL
    private let fm = FileManager.default
    private let lock = NSLock()

    public init(directory: URL, clock: Clock, retentionDays: Int) {
        self.directory = directory
        self.clock = clock
        self.retentionDays = retentionDays
        self.logURL = directory.appendingPathComponent("events.jsonl")
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func record(reason: TriggerReason, image: CapturedImage?, at date: Date) -> IntrusionEvent {
        lock.lock(); defer { lock.unlock() }
        var relativePath: String?
        if let image {
            // Sub-second same-reason collisions are prevented by SentinelCore's cooldown.
            let name = "shame/\(Int(date.timeIntervalSince1970))-\(reason.rawValue).jpg"
            let fileURL = directory.appendingPathComponent(name)
            try? fm.createDirectory(at: fileURL.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)
            try? image.jpegData.write(to: fileURL)
            relativePath = name
        }
        let event = IntrusionEvent(timestamp: date, reason: reason, imagePath: relativePath)
        appendLogLine(event)
        return event
    }

    public func loadEvents(limit: Int) -> [IntrusionEvent] {
        lock.lock(); defer { lock.unlock() }
        return readAllEvents().sorted { $0.timestamp > $1.timestamp }.prefix(limit).map { $0 }
    }

    public func purgeExpired() {
        lock.lock(); defer { lock.unlock() }
        let cutoff = clock.now().addingTimeInterval(-Double(retentionDays) * 24 * 3600)
        let kept = readAllEvents().filter { event in
            if event.timestamp < cutoff {
                if let p = event.imagePath {
                    let fileURL = directory.appendingPathComponent(p)
                    // If deletion fails but the file still exists (e.g. permissions),
                    // keep the log entry so the next purge retries — never orphan a
                    // sensitive image while forgetting it in the log (spec §9 / KVKK).
                    if (try? fm.removeItem(at: fileURL)) == nil,
                       fm.fileExists(atPath: fileURL.path) {
                        return true
                    }
                }
                return false
            }
            return true
        }
        rewriteLog(kept)
    }

    // MARK: - Private

    private func appendLogLine(_ event: IntrusionEvent) {
        guard let line = try? jsonLine(event) else { return }
        if fm.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: logURL)
        }
    }

    private func rewriteLog(_ events: [IntrusionEvent]) {
        let data = events.compactMap { try? jsonLine($0) }
            .reduce(into: Data()) { $0.append($1) }
        try? data.write(to: logURL, options: .atomic)
    }

    private func readAllEvents() -> [IntrusionEvent] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        return text.split(separator: "\n").compactMap {
            try? decoder.decode(IntrusionEvent.self, from: Data($0.utf8))
        }
    }

    private func jsonLine(_ event: IntrusionEvent) throws -> Data {
        var data = try JSONEncoder().encode(event)
        data.append(0x0A) // newline
        return data
    }
}
