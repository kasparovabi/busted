import Foundation

/// Non-secret runtime configuration. Lives at
/// ~/Library/Application Support/Busted/config.json (never committed).
/// The Telegram bot token is NEVER in this file — it is read from the
/// SecretStore (Keychain) per spec §10.
public struct Config: Codable, Sendable, Equatable {
    public var ownerChatID: Int64
    public var evidenceRetentionDays: Int
    public var graceSeconds: Int
    /// Saved on first iPhone pairing (Faz 3.0). Nil = not paired yet.
    public var iphonePeripheralUUID: String?
    /// Fallback identifier for iPhone (Faz 3.0). iPhone privacy mode may
    /// rotate the BLE MAC → CBPeripheral.identifier; name is more stable.
    public var iphonePeripheralName: String?
    public var presenceToken: String?   // Faz 2 reserved; nil in MVP

    // Faz 3.0 RSSI proximity gating (defaults mirror ProximityConfig.default).
    public var rssiEnterThresholdDbm: Double
    public var rssiExitThresholdDbm: Double
    public var rssiAbsentGraceSeconds: Double
    public var rssiPresentConfirmSeconds: Double
    public var rssiKalmanQ: Double
    public var rssiKalmanR: Double

    // AttentionEngine camera gating (defaults mirror AttentionConfig.default — aggressive).
    public var camNearnessRampStart: Double
    public var camNearnessRampFull: Double
    public var camYawZeroRadians: Double
    public var camPitchPeakRadians: Double
    public var camPitchBandRadians: Double
    public var camOnAxisWhenPoseUnknown: Double
    public var camGazeRadiusThreshold: Double
    public var camGazeWhenUnknownButOnAxis: Double
    public var camTriggerThreshold: Double
    public var camDecayPerSecond: Double
    public var camMinDwellSeconds: Double
    public var camStrongDwellSeconds: Double
    public var camCrowdPenalty: Double
    public var camNearSoloThreshold: Double

    enum CodingKeys: String, CodingKey {
        case ownerChatID, evidenceRetentionDays, graceSeconds,
             iphonePeripheralUUID, iphonePeripheralName, presenceToken,
             rssiEnterThresholdDbm, rssiExitThresholdDbm, rssiAbsentGraceSeconds,
             rssiPresentConfirmSeconds, rssiKalmanQ, rssiKalmanR,
             camNearnessRampStart, camNearnessRampFull, camYawZeroRadians,
             camPitchPeakRadians, camPitchBandRadians, camOnAxisWhenPoseUnknown,
             camGazeRadiusThreshold, camGazeWhenUnknownButOnAxis,
             camTriggerThreshold, camDecayPerSecond, camMinDwellSeconds,
             camStrongDwellSeconds, camCrowdPenalty, camNearSoloThreshold
    }

    public init(ownerChatID: Int64, evidenceRetentionDays: Int = 14,
                graceSeconds: Int = 10,
                iphonePeripheralUUID: String? = nil,
                iphonePeripheralName: String? = nil,
                presenceToken: String? = nil,
                rssiEnterThresholdDbm: Double = ProximityConfig.default.enterThresholdDbm,
                rssiExitThresholdDbm: Double = ProximityConfig.default.exitThresholdDbm,
                rssiAbsentGraceSeconds: Double = ProximityConfig.default.absentGraceSeconds,
                rssiPresentConfirmSeconds: Double = ProximityConfig.default.presentConfirmSeconds,
                rssiKalmanQ: Double = ProximityConfig.default.kalmanQ,
                rssiKalmanR: Double = ProximityConfig.default.kalmanR,
                camNearnessRampStart: Double = AttentionConfig.default.nearnessRampStart,
                camNearnessRampFull: Double = AttentionConfig.default.nearnessRampFull,
                camYawZeroRadians: Double = AttentionConfig.default.yawZeroRadians,
                camPitchPeakRadians: Double = AttentionConfig.default.pitchPeakRadians,
                camPitchBandRadians: Double = AttentionConfig.default.pitchBandRadians,
                camOnAxisWhenPoseUnknown: Double = AttentionConfig.default.onAxisWhenPoseUnknown,
                camGazeRadiusThreshold: Double = AttentionConfig.default.gazeRadiusThreshold,
                camGazeWhenUnknownButOnAxis: Double = AttentionConfig.default.gazeWhenUnknownButOnAxis,
                camTriggerThreshold: Double = AttentionConfig.default.triggerThreshold,
                camDecayPerSecond: Double = AttentionConfig.default.decayPerSecond,
                camMinDwellSeconds: Double = AttentionConfig.default.minDwellSeconds,
                camStrongDwellSeconds: Double = AttentionConfig.default.strongDwellSeconds,
                camCrowdPenalty: Double = AttentionConfig.default.crowdPenalty,
                camNearSoloThreshold: Double = AttentionConfig.default.nearSoloThreshold) {
        self.ownerChatID = ownerChatID
        self.evidenceRetentionDays = evidenceRetentionDays
        self.graceSeconds = graceSeconds
        self.iphonePeripheralUUID = iphonePeripheralUUID
        self.iphonePeripheralName = iphonePeripheralName
        self.presenceToken = presenceToken
        self.rssiEnterThresholdDbm = rssiEnterThresholdDbm
        self.rssiExitThresholdDbm = rssiExitThresholdDbm
        self.rssiAbsentGraceSeconds = rssiAbsentGraceSeconds
        self.rssiPresentConfirmSeconds = rssiPresentConfirmSeconds
        self.rssiKalmanQ = rssiKalmanQ
        self.rssiKalmanR = rssiKalmanR
        self.camNearnessRampStart = camNearnessRampStart
        self.camNearnessRampFull = camNearnessRampFull
        self.camYawZeroRadians = camYawZeroRadians
        self.camPitchPeakRadians = camPitchPeakRadians
        self.camPitchBandRadians = camPitchBandRadians
        self.camOnAxisWhenPoseUnknown = camOnAxisWhenPoseUnknown
        self.camGazeRadiusThreshold = camGazeRadiusThreshold
        self.camGazeWhenUnknownButOnAxis = camGazeWhenUnknownButOnAxis
        self.camTriggerThreshold = camTriggerThreshold
        self.camDecayPerSecond = camDecayPerSecond
        self.camMinDwellSeconds = camMinDwellSeconds
        self.camStrongDwellSeconds = camStrongDwellSeconds
        self.camCrowdPenalty = camCrowdPenalty
        self.camNearSoloThreshold = camNearSoloThreshold
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ownerChatID = try c.decode(Int64.self, forKey: .ownerChatID)
        evidenceRetentionDays = try c.decodeIfPresent(Int.self, forKey: .evidenceRetentionDays) ?? 14
        graceSeconds = try c.decodeIfPresent(Int.self, forKey: .graceSeconds) ?? 10
        iphonePeripheralUUID = try c.decodeIfPresent(String.self, forKey: .iphonePeripheralUUID)
        iphonePeripheralName = try c.decodeIfPresent(String.self, forKey: .iphonePeripheralName)
        presenceToken = try c.decodeIfPresent(String.self, forKey: .presenceToken)
        let d = ProximityConfig.default
        rssiEnterThresholdDbm = try c.decodeIfPresent(Double.self, forKey: .rssiEnterThresholdDbm) ?? d.enterThresholdDbm
        rssiExitThresholdDbm = try c.decodeIfPresent(Double.self, forKey: .rssiExitThresholdDbm) ?? d.exitThresholdDbm
        rssiAbsentGraceSeconds = try c.decodeIfPresent(Double.self, forKey: .rssiAbsentGraceSeconds) ?? d.absentGraceSeconds
        rssiPresentConfirmSeconds = try c.decodeIfPresent(Double.self, forKey: .rssiPresentConfirmSeconds) ?? d.presentConfirmSeconds
        rssiKalmanQ = try c.decodeIfPresent(Double.self, forKey: .rssiKalmanQ) ?? d.kalmanQ
        rssiKalmanR = try c.decodeIfPresent(Double.self, forKey: .rssiKalmanR) ?? d.kalmanR
        let a = AttentionConfig.default
        camNearnessRampStart = try c.decodeIfPresent(Double.self, forKey: .camNearnessRampStart) ?? a.nearnessRampStart
        camNearnessRampFull = try c.decodeIfPresent(Double.self, forKey: .camNearnessRampFull) ?? a.nearnessRampFull
        camYawZeroRadians = try c.decodeIfPresent(Double.self, forKey: .camYawZeroRadians) ?? a.yawZeroRadians
        camPitchPeakRadians = try c.decodeIfPresent(Double.self, forKey: .camPitchPeakRadians) ?? a.pitchPeakRadians
        camPitchBandRadians = try c.decodeIfPresent(Double.self, forKey: .camPitchBandRadians) ?? a.pitchBandRadians
        camOnAxisWhenPoseUnknown = try c.decodeIfPresent(Double.self, forKey: .camOnAxisWhenPoseUnknown) ?? a.onAxisWhenPoseUnknown
        camGazeRadiusThreshold = try c.decodeIfPresent(Double.self, forKey: .camGazeRadiusThreshold) ?? a.gazeRadiusThreshold
        camGazeWhenUnknownButOnAxis = try c.decodeIfPresent(Double.self, forKey: .camGazeWhenUnknownButOnAxis) ?? a.gazeWhenUnknownButOnAxis
        camTriggerThreshold = try c.decodeIfPresent(Double.self, forKey: .camTriggerThreshold) ?? a.triggerThreshold
        camDecayPerSecond = try c.decodeIfPresent(Double.self, forKey: .camDecayPerSecond) ?? a.decayPerSecond
        camMinDwellSeconds = try c.decodeIfPresent(Double.self, forKey: .camMinDwellSeconds) ?? a.minDwellSeconds
        camStrongDwellSeconds = try c.decodeIfPresent(Double.self, forKey: .camStrongDwellSeconds) ?? a.strongDwellSeconds
        camCrowdPenalty = try c.decodeIfPresent(Double.self, forKey: .camCrowdPenalty) ?? a.crowdPenalty
        camNearSoloThreshold = try c.decodeIfPresent(Double.self, forKey: .camNearSoloThreshold) ?? a.nearSoloThreshold
    }

    /// Maps the persisted rssi* fields into the engine's value type.
    public var proximityConfig: ProximityConfig {
        ProximityConfig(enterThresholdDbm: rssiEnterThresholdDbm,
                        exitThresholdDbm: rssiExitThresholdDbm,
                        absentGraceSeconds: rssiAbsentGraceSeconds,
                        presentConfirmSeconds: rssiPresentConfirmSeconds,
                        kalmanQ: rssiKalmanQ,
                        kalmanR: rssiKalmanR)
    }

    /// Maps the persisted cam* fields into the attention engine's value type.
    public var attentionConfig: AttentionConfig {
        AttentionConfig(nearnessRampStart: camNearnessRampStart,
                        nearnessRampFull: camNearnessRampFull,
                        yawZeroRadians: camYawZeroRadians,
                        pitchPeakRadians: camPitchPeakRadians,
                        pitchBandRadians: camPitchBandRadians,
                        onAxisWhenPoseUnknown: camOnAxisWhenPoseUnknown,
                        gazeRadiusThreshold: camGazeRadiusThreshold,
                        gazeWhenUnknownButOnAxis: camGazeWhenUnknownButOnAxis,
                        triggerThreshold: camTriggerThreshold,
                        decayPerSecond: camDecayPerSecond,
                        minDwellSeconds: camMinDwellSeconds,
                        strongDwellSeconds: camStrongDwellSeconds,
                        crowdPenalty: camCrowdPenalty,
                        nearSoloThreshold: camNearSoloThreshold)
    }

    public static func decode(from data: Data) throws -> Config {
        try JSONDecoder().decode(Config.self, from: data)
    }

    // MARK: Secret token

    public static let telegramTokenKey = "com.busted.app.telegramToken"

    public static func telegramToken(from store: SecretStore) -> String? {
        store.string(forKey: telegramTokenKey)
    }
}
