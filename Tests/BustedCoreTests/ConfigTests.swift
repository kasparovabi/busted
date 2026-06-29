import XCTest
@testable import BustedCore

final class ConfigTests: XCTestCase {
    func test_decodesJSON_withOwnerChatID() throws {
        let json = Data(#"{"ownerChatID": 12345}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.ownerChatID, 12345)
        XCTAssertEqual(cfg.evidenceRetentionDays, 14) // default
    }

    func test_decodesJSON_withOverrides() throws {
        let json = Data(#"{"ownerChatID": 9, "evidenceRetentionDays": 7}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.evidenceRetentionDays, 7)
    }

    func test_tokenComesFromSecretStore_notConfigFile() {
        let secrets = InMemorySecretStore()
        secrets.set("BOT:abc", forKey: Config.telegramTokenKey)
        XCTAssertEqual(Config.telegramToken(from: secrets), "BOT:abc")
    }

    func test_missingToken_isNil() {
        XCTAssertNil(Config.telegramToken(from: InMemorySecretStore()))
    }

    func test_graceSeconds_defaultsTo10_whenAbsent() throws {
        let json = Data(#"{"ownerChatID": 12345}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.graceSeconds, 10) // default
    }

    func test_graceSeconds_decodesOverride() throws {
        let json = Data(#"{"ownerChatID": 9, "graceSeconds": 7}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.graceSeconds, 7)
    }

    func test_iphonePeripheral_decodesWhenPresent() throws {
        let json = Data(#"{"ownerChatID": 1, "iphonePeripheralUUID": "ABCDEF12-3456-7890-ABCD-EF1234567890", "iphonePeripheralName": "Mehmet'in iPhone"}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.iphonePeripheralUUID, "ABCDEF12-3456-7890-ABCD-EF1234567890")
        XCTAssertEqual(cfg.iphonePeripheralName, "Mehmet'in iPhone")
    }

    func test_iphonePeripheral_decodesAsNil_whenAbsent() throws {
        let json = Data(#"{"ownerChatID": 1}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertNil(cfg.iphonePeripheralUUID)
        XCTAssertNil(cfg.iphonePeripheralName)
    }

    func test_rssiFields_decodeWhenPresent() throws {
        let json = Data(#"""
        {"ownerChatID": 1,
         "rssiEnterThresholdDbm": -55,
         "rssiExitThresholdDbm": -80,
         "rssiAbsentGraceSeconds": 30,
         "rssiPresentConfirmSeconds": 5,
         "rssiKalmanQ": 2.0,
         "rssiKalmanR": 7.0}
        """#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.rssiEnterThresholdDbm, -55)
        XCTAssertEqual(cfg.rssiExitThresholdDbm, -80)
        XCTAssertEqual(cfg.rssiAbsentGraceSeconds, 30)
        XCTAssertEqual(cfg.rssiPresentConfirmSeconds, 5)
        XCTAssertEqual(cfg.rssiKalmanQ, 2.0)
        XCTAssertEqual(cfg.rssiKalmanR, 7.0)
    }

    func test_rssiFields_defaultWhenAbsent() throws {
        let json = Data(#"{"ownerChatID": 1}"#.utf8)
        let cfg = try Config.decode(from: json)
        let d = ProximityConfig.default
        XCTAssertEqual(cfg.rssiEnterThresholdDbm, d.enterThresholdDbm)
        XCTAssertEqual(cfg.rssiExitThresholdDbm, d.exitThresholdDbm)
        XCTAssertEqual(cfg.rssiAbsentGraceSeconds, d.absentGraceSeconds)
        XCTAssertEqual(cfg.rssiPresentConfirmSeconds, d.presentConfirmSeconds)
        XCTAssertEqual(cfg.rssiKalmanQ, d.kalmanQ)
        XCTAssertEqual(cfg.rssiKalmanR, d.kalmanR)
    }

    func test_proximityConfig_mapsFields() throws {
        let json = Data(#"""
        {"ownerChatID": 1,
         "rssiEnterThresholdDbm": -55,
         "rssiExitThresholdDbm": -80,
         "rssiAbsentGraceSeconds": 30,
         "rssiPresentConfirmSeconds": 5,
         "rssiKalmanQ": 2.0,
         "rssiKalmanR": 7.0}
        """#.utf8)
        let cfg = try Config.decode(from: json)
        let pc = cfg.proximityConfig
        XCTAssertEqual(pc, ProximityConfig(enterThresholdDbm: -55, exitThresholdDbm: -80,
            absentGraceSeconds: 30, presentConfirmSeconds: 5, kalmanQ: 2.0, kalmanR: 7.0))
    }

    func test_proximityConfig_defaultsRoundTripToProximityDefault() throws {
        let json = Data(#"{"ownerChatID": 1}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.proximityConfig, ProximityConfig.default)
    }

    func test_camFields_decodeWhenPresent() throws {
        let json = Data(#"""
        {"ownerChatID": 1,
         "camNearnessRampStart": 0.05,
         "camNearnessRampFull": 0.25,
         "camYawZeroRadians": 0.4,
         "camPitchPeakRadians": 0.2,
         "camPitchBandRadians": 0.9,
         "camOnAxisWhenPoseUnknown": 0.6,
         "camGazeRadiusThreshold": 0.3,
         "camGazeWhenUnknownButOnAxis": 0.55,
         "camTriggerThreshold": 1.0,
         "camDecayPerSecond": 0.6,
         "camMinDwellSeconds": 0.7,
         "camStrongDwellSeconds": 0.4,
         "camCrowdPenalty": 0.3,
         "camNearSoloThreshold": 0.35}
        """#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.camNearnessRampStart, 0.05)
        XCTAssertEqual(cfg.camNearnessRampFull, 0.25)
        XCTAssertEqual(cfg.camYawZeroRadians, 0.4)
        XCTAssertEqual(cfg.camPitchPeakRadians, 0.2)
        XCTAssertEqual(cfg.camPitchBandRadians, 0.9)
        XCTAssertEqual(cfg.camOnAxisWhenPoseUnknown, 0.6)
        XCTAssertEqual(cfg.camGazeRadiusThreshold, 0.3)
        XCTAssertEqual(cfg.camGazeWhenUnknownButOnAxis, 0.55)
        XCTAssertEqual(cfg.camTriggerThreshold, 1.0)
        XCTAssertEqual(cfg.camDecayPerSecond, 0.6)
        XCTAssertEqual(cfg.camMinDwellSeconds, 0.7)
        XCTAssertEqual(cfg.camStrongDwellSeconds, 0.4)
        XCTAssertEqual(cfg.camCrowdPenalty, 0.3)
        XCTAssertEqual(cfg.camNearSoloThreshold, 0.35)
    }

    func test_camFields_defaultWhenAbsent() throws {
        let json = Data(#"{"ownerChatID": 1}"#.utf8)
        let cfg = try Config.decode(from: json)
        XCTAssertEqual(cfg.attentionConfig, AttentionConfig.default)
    }

    func test_attentionConfig_mapsFields() throws {
        let json = Data(#"""
        {"ownerChatID": 1,
         "camTriggerThreshold": 1.0,
         "camMinDwellSeconds": 0.7}
        """#.utf8)
        let cfg = try Config.decode(from: json)
        let ac = cfg.attentionConfig
        XCTAssertEqual(ac.triggerThreshold, 1.0)
        XCTAssertEqual(ac.minDwellSeconds, 0.7)
        XCTAssertEqual(ac.nearnessRampStart, AttentionConfig.default.nearnessRampStart)
    }
}
