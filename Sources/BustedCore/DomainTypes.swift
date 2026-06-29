import Foundation

public enum BustedCore {
    public static let version = "0.1.0"
}

/// What physically triggered an intrusion.
public enum TriggerReason: String, Codable, Sendable, CaseIterable {
    case keyboard, mouse, camera, power
}

/// One recorded intrusion. `imagePath` is relative to the evidence directory.
public struct IntrusionEvent: Codable, Sendable, Equatable {
    public let timestamp: Date
    public let reason: TriggerReason
    public let imagePath: String?

    public init(timestamp: Date, reason: TriggerReason, imagePath: String?) {
        self.timestamp = timestamp
        self.reason = reason
        self.imagePath = imagePath
    }
}

/// Finite states of the sentinel. Mirrors spec §6.
public enum SentinelState: String, Sendable, Equatable {
    case disarmed, armed, triggered, showing, cooldown
}

/// JPEG bytes captured at trigger time (nil when camera unavailable).
public struct CapturedImage: Sendable, Equatable {
    public let jpegData: Data
    public init(jpegData: Data) { self.jpegData = jpegData }
}

/// Time windows (seconds). Mirrors spec §6.
public struct SentinelTimings: Sendable, Equatable {
    public let grace: TimeInterval
    public let showDuration: TimeInterval
    public let cooldown: TimeInterval

    public init(grace: TimeInterval, showDuration: TimeInterval, cooldown: TimeInterval) {
        self.grace = grace
        self.showDuration = showDuration
        self.cooldown = cooldown
    }

    /// Unit-test fixture. The running app takes grace from `Config.graceSeconds`
    /// (default 10) and builds an explicit `SentinelTimings` in `AppWiring`;
    /// the live path no longer relies on this constant's grace (20).
    public static let `default` = SentinelTimings(grace: 20, showDuration: 8, cooldown: 30)
}
