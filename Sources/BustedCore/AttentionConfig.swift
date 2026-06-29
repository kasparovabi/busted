import Foundation

/// One processed camera frame, produced by the App adapter from Vision
/// results. Foundation-only value type so Core stays testable without
/// Vision/AppKit.
public struct FaceSample: Sendable, Equatable {
    public var facePresent: Bool
    /// Largest face boundingBox.height as a fraction of frame height; 0 if no face.
    public var faceHeightFraction: Double
    /// Vision yaw in radians, or nil if pose is unavailable.
    public var yawRadians: Double?
    /// Vision pitch in radians, or nil if pose is unavailable.
    public var pitchRadians: Double?
    /// Phase B: VNDetectHumanRectangles channel. Warms the engine only; never fires alone.
    public var personPresent: Bool
    /// Number of detected faces; a soft suppressor for distant talkers.
    public var faceCount: Int
    /// Mean pupil offset from eye-center on the horizontal axis, normalized by
    /// eye width (~[-0.5, 0.5]). nil when pupils are unavailable/unreliable
    /// (glasses, distance, low landmark confidence). Coarse 2D-webcam gaze.
    public var gazeOffsetX: Double?
    /// Mean pupil offset on the vertical axis, normalized by eye height. nil
    /// under the same conditions as `gazeOffsetX`.
    public var gazeOffsetY: Double?

    public init(facePresent: Bool,
                faceHeightFraction: Double,
                yawRadians: Double? = nil,
                pitchRadians: Double? = nil,
                personPresent: Bool = false,
                faceCount: Int = 0,
                gazeOffsetX: Double? = nil,
                gazeOffsetY: Double? = nil) {
        self.facePresent = facePresent
        self.faceHeightFraction = faceHeightFraction
        self.yawRadians = yawRadians
        self.pitchRadians = pitchRadians
        self.personPresent = personPresent
        self.faceCount = faceCount
        self.gazeOffsetX = gazeOffsetX
        self.gazeOffsetY = gazeOffsetY
    }
}

/// Tunable thresholds for the graded-fusion attention engine. `.default` is
/// the AGGRESSIVE profile per the 2026-06-18 user decision: low trigger
/// threshold (0.8) and short min-dwell (0.5 s) so a seated attentive person at
/// ~1 m is caught in ~1-2 s, while transient walk-pasts and distant off-axis
/// talkers stay below threshold via the orientation + dwell + crowd axes.
public struct AttentionConfig: Sendable, Equatable {
    public var nearnessRampStart: Double      // below → nearness 0
    public var nearnessRampFull: Double       // above → nearness 1; linear between
    public var yawZeroRadians: Double         // onAxis yaw factor reaches 0 here
    public var pitchPeakRadians: Double       // pitch factor peaks (looking at screen)
    public var pitchBandRadians: Double       // half-band; outside → 0
    public var onAxisWhenPoseUnknown: Double  // weight when gaze AND pose nil (Tier 3)
    public var gazeRadiusThreshold: Double    // gazeScore reaches 0 at this hypot offset
    public var gazeWhenUnknownButOnAxis: Double // Tier-2 cap (gaze nil, pose present)
    public var triggerThreshold: Double       // leaky-integrator fire level
    public var decayPerSecond: Double         // score retention per second
    public var minDwellSeconds: Double        // min wall-clock from first positive to fire
    public var strongDwellSeconds: Double     // Tier-3 very-near + tight-axis short path
    public var crowdPenalty: Double           // contribution multiplier when crowded & not near
    public var nearSoloThreshold: Double      // nearness above which crowdPenalty is not applied

    public init(nearnessRampStart: Double,
                nearnessRampFull: Double,
                yawZeroRadians: Double,
                pitchPeakRadians: Double,
                pitchBandRadians: Double,
                onAxisWhenPoseUnknown: Double,
                gazeRadiusThreshold: Double,
                gazeWhenUnknownButOnAxis: Double,
                triggerThreshold: Double,
                decayPerSecond: Double,
                minDwellSeconds: Double,
                strongDwellSeconds: Double,
                crowdPenalty: Double,
                nearSoloThreshold: Double) {
        self.nearnessRampStart = nearnessRampStart
        self.nearnessRampFull = nearnessRampFull
        self.yawZeroRadians = yawZeroRadians
        self.pitchPeakRadians = pitchPeakRadians
        self.pitchBandRadians = pitchBandRadians
        self.onAxisWhenPoseUnknown = onAxisWhenPoseUnknown
        self.gazeRadiusThreshold = gazeRadiusThreshold
        self.gazeWhenUnknownButOnAxis = gazeWhenUnknownButOnAxis
        self.triggerThreshold = triggerThreshold
        self.decayPerSecond = decayPerSecond
        self.minDwellSeconds = minDwellSeconds
        self.strongDwellSeconds = strongDwellSeconds
        self.crowdPenalty = crowdPenalty
        self.nearSoloThreshold = nearSoloThreshold
    }

    public static let `default` = AttentionConfig(
        nearnessRampStart: 0.10,
        nearnessRampFull: 0.30,
        yawZeroRadians: 0.524,
        pitchPeakRadians: 0.175,
        pitchBandRadians: 0.873,
        onAxisWhenPoseUnknown: 0.20,
        gazeRadiusThreshold: 0.25,
        gazeWhenUnknownButOnAxis: 0.6,
        triggerThreshold: 0.8,
        decayPerSecond: 0.5,
        minDwellSeconds: 0.5,
        strongDwellSeconds: 0.3,
        crowdPenalty: 0.4,
        nearSoloThreshold: 0.30
    )
}
