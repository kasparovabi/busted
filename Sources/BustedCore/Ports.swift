import Foundation

/// Injectable time source so grace/cooldown/purge are deterministic in tests.
public protocol Clock: Sendable {
    func now() -> Date
}

/// Persists an event (writing the JPEG if present) and returns the event with
/// `imagePath` filled in.
public protocol EvidenceRecording: Sendable {
    func record(reason: TriggerReason, image: CapturedImage?, at date: Date) -> IntrusionEvent
}

/// Drives the fullscreen show. Implemented by an AppKit adapter; faked in tests.
public protocol ShowControlling: AnyObject, Sendable {
    func startShow(for event: IntrusionEvent)
    func appendPhoto(_ image: CapturedImage?)
    func stopShow()
}

/// Sends owner notifications (Telegram in production).
public protocol Notifying: Sendable {
    func notifyIntrusion(_ event: IntrusionEvent)
    func notifyText(_ text: String)
}

/// Minimal HTTP port for the Telegram bridge (injected URLSession in production).
public struct HTTPResponse: Sendable, Equatable {
    public let status: Int
    public let body: Data
    public init(status: Int, body: Data) { self.status = status; self.body = body }
}

public protocol HTTPClient: Sendable {
    func get(_ url: String) async throws -> HTTPResponse
    func postMultipartJPEG(_ url: String, fields: [String: String], jpeg: Data) async throws -> HTTPResponse
}

/// Secret storage port (Keychain in production).
public protocol SecretStore: Sendable {
    func string(forKey key: String) -> String?
    func set(_ value: String, forKey key: String)
}
