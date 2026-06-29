import Foundation
@testable import BustedCore

final class FakeClock: Clock, @unchecked Sendable {
    var current: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_000_000)) { current = start }
    func now() -> Date { current }
    func advance(_ seconds: TimeInterval) { current.addTimeInterval(seconds) }
}

final class FakeShow: ShowControlling, @unchecked Sendable {
    var started: [IntrusionEvent] = []
    var appended = 0
    var stopped = 0
    func startShow(for event: IntrusionEvent) { started.append(event) }
    func appendPhoto(_ image: CapturedImage?) { appended += 1 }
    func stopShow() { stopped += 1 }
}

final class FakeNotifier: Notifying, @unchecked Sendable {
    var intrusions: [IntrusionEvent] = []
    var texts: [String] = []
    func notifyIntrusion(_ event: IntrusionEvent) { intrusions.append(event) }
    func notifyText(_ text: String) { texts.append(text) }
}

final class FakeEvidence: EvidenceRecording, @unchecked Sendable {
    var recorded: [IntrusionEvent] = []
    func record(reason: TriggerReason, image: CapturedImage?, at date: Date) -> IntrusionEvent {
        let e = IntrusionEvent(timestamp: date, reason: reason,
                               imagePath: image == nil ? nil : "shame/\(date.timeIntervalSince1970).jpg")
        recorded.append(e)
        return e
    }
}

final class FakeHTTPClient: HTTPClient, @unchecked Sendable {
    var getResponses: [String: HTTPResponse] = [:]
    var getCalls: [String] = []
    var postCalls: [(url: String, fields: [String: String])] = []
    var failGet = false

    func get(_ url: String) async throws -> HTTPResponse {
        getCalls.append(url)
        if failGet { throw URLError(.notConnectedToInternet) }
        for (key, resp) in getResponses where url.contains(key) { return resp }
        return HTTPResponse(status: 200, body: Data(#"{"ok":true,"result":[]}"#.utf8))
    }
    func postMultipartJPEG(_ url: String, fields: [String: String], jpeg: Data) async throws -> HTTPResponse {
        postCalls.append((url, fields))
        if failGet { throw URLError(.notConnectedToInternet) }
        return HTTPResponse(status: 200, body: Data(#"{"ok":true}"#.utf8))
    }
}

final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private var store: [String: String] = [:]
    func string(forKey key: String) -> String? { store[key] }
    func set(_ value: String, forKey key: String) { store[key] = value }
}
