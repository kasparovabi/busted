import Foundation

/// Tunable thresholds for RSSI proximity gating. Defaults match the
/// 2026-06-01 user decisions: strict enter (-60 dBm so a disarm needs the
/// phone ~1-2 m away), 18 dBm hysteresis band to exit, and a 25 s grace
/// that yields ~50 s double-grace on a macOS BLE stack drop.
public struct ProximityConfig: Sendable, Equatable {
    public var enterThresholdDbm: Double      // default -60
    public var exitThresholdDbm: Double       // default -78
    public var absentGraceSeconds: Double     // default 25
    public var presentConfirmSeconds: Double  // default 4
    public var kalmanQ: Double                // default 1.0
    public var kalmanR: Double                // default 9.0

    public init(enterThresholdDbm: Double,
                exitThresholdDbm: Double,
                absentGraceSeconds: Double,
                presentConfirmSeconds: Double,
                kalmanQ: Double,
                kalmanR: Double) {
        self.enterThresholdDbm = enterThresholdDbm
        self.exitThresholdDbm = exitThresholdDbm
        self.absentGraceSeconds = absentGraceSeconds
        self.presentConfirmSeconds = presentConfirmSeconds
        self.kalmanQ = kalmanQ
        self.kalmanR = kalmanR
    }

    public static let `default` = ProximityConfig(
        enterThresholdDbm: -60,
        exitThresholdDbm: -78,
        absentGraceSeconds: 25,
        presentConfirmSeconds: 4,
        kalmanQ: 1.0,
        kalmanR: 9.0
    )
}
