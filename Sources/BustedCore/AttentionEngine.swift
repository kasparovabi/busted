import Foundation

/// Graded-fusion attention engine over a stream of processed camera frames.
///
/// It replaces the old 3-AND boolean gate (height >= 25% AND |yaw| < 18° AND 3
/// consecutive zero-tolerance frames) with a leaky integrator over a graded
/// per-frame contribution. Rejection lives on the orientation + dwell + crowd
/// axes, NOT on distance — distance is deliberately loosened via a linear
/// nearness ramp so a person at ~1 m is no longer cut off by a hard cliff.
///
/// Per frame: `contribution = nearness * onAxis * crowdFactor`. The score
/// decays geometrically (`decayPerSecond` per second) and accumulates the
/// contribution. It fires when `score >= triggerThreshold` AND the wall-clock
/// since the first positive frame is `>= minDwellSeconds` (or
/// `strongDwellSeconds` for a Tier-3 very-near, tight-axis stare). A single
/// strong frame cannot fire — the dwell guard absorbs it. After firing, the
/// score resets to 0 (debounce). The dwell window resets whenever the score
/// returns to 0 (no candidate present).
///
/// Time is injected per call via `at: Date` (no Clock); the adapter passes
/// `Date()`, tests pass synthetic dates — mirroring RssiProximityEngine.
public final class AttentionEngine: @unchecked Sendable {
    private let config: AttentionConfig
    private let onTrigger: @Sendable () -> Void

    /// Internal Tier-3 yaw gate (NOT config): a very-near, very-on-axis stare
    /// (|yaw| < ~12°) takes the short strongDwell path.
    private let tightYawRadians = 0.21

    public private(set) var score: Double = 0

    private var firstPositiveAt: Date?
    private var lastFeedAt: Date?

    public init(config: AttentionConfig,
                onTrigger: @escaping @Sendable () -> Void) {
        self.config = config
        self.onTrigger = onTrigger
    }

    // MARK: graded factors

    private func nearness(_ h: Double) -> Double {
        if h <= config.nearnessRampStart { return 0 }
        if h >= config.nearnessRampFull { return 1 }
        return (h - config.nearnessRampStart)
            / (config.nearnessRampFull - config.nearnessRampStart)
    }

    /// Graded look-away suppressor from coarse 2D pupil offset. eyes-centered ≈
    /// 1, eyes clearly away ≈ 0. nil offsets are handled by the caller (Tier 2/3).
    private func gazeScore(_ offX: Double, _ offY: Double) -> Double {
        max(0, 1 - hypot(offX, offY) / config.gazeRadiusThreshold)
    }

    private func poseFactor(yaw: Double, pitch: Double) -> Double {
        let yawFactor = max(0, 1 - abs(yaw) / config.yawZeroRadians)
        let pitchDelta = abs(pitch - config.pitchPeakRadians)
        let pitchFactor = pitchDelta >= config.pitchBandRadians
            ? 0
            : (1 - pitchDelta / config.pitchBandRadians)
        return yawFactor * pitchFactor
    }

    /// Three-tier on-axis weight. Gaze is a graded suppressor, never a hard gate.
    /// Tier 1 (gaze present): headOn * gazeScore, where headOn folds in pose if
    /// available, else 1.0. A turned head + centered iris is held down by headOn.
    /// Tier 2 (gaze nil, pose present): pose factor, capped so a pupil-less but
    /// genuinely attentive person is not left dead. Tier 3 (both nil): the small
    /// mere-presence weight — near + sustained still eventually fires.
    private func onAxis(yaw: Double?, pitch: Double?,
                        gazeX: Double?, gazeY: Double?) -> Double {
        if let gx = gazeX, let gy = gazeY {
            let headOn: Double
            if let yaw, let pitch { headOn = poseFactor(yaw: yaw, pitch: pitch) }
            else { headOn = 1.0 }
            return headOn * gazeScore(gx, gy)
        }
        if let yaw, let pitch {
            return min(config.gazeWhenUnknownButOnAxis, poseFactor(yaw: yaw, pitch: pitch))
        }
        return config.onAxisWhenPoseUnknown
    }

    // MARK: feed — called on every processed frame

    public func feed(_ sample: FaceSample, at date: Date) {
        let dt = lastFeedAt.map { date.timeIntervalSince($0) } ?? 0
        lastFeedAt = date

        let near = sample.facePresent ? nearness(sample.faceHeightFraction) : 0
        let axis = sample.facePresent
            ? onAxis(yaw: sample.yawRadians, pitch: sample.pitchRadians,
                     gazeX: sample.gazeOffsetX, gazeY: sample.gazeOffsetY)
            : 0
        let crowded = sample.faceCount >= 2 && near < config.nearSoloThreshold
        let crowdFactor = crowded ? config.crowdPenalty : 1.0
        let contribution = near * axis * crowdFactor

        score = max(0, score * pow(config.decayPerSecond, dt) + contribution)

        if score <= 0 {
            firstPositiveAt = nil
            return
        }
        if firstPositiveAt == nil { firstPositiveAt = date }

        // Tier-3 fast path: very near + tight axis + pitch in band → short
        // strongDwell. Additionally gated on MEASURED eye contact (gaze present
        // and gazeScore > 0.7) so the short path only fires when we actually saw
        // the pupils on screen; otherwise the normal minDwell applies.
        let gazeOnScreen: Bool
        if let gx = sample.gazeOffsetX, let gy = sample.gazeOffsetY {
            gazeOnScreen = gazeScore(gx, gy) > 0.7
        } else {
            gazeOnScreen = false
        }
        let fastPath = near >= 1.0
            && gazeOnScreen
            && (sample.yawRadians.map { abs($0) < tightYawRadians } ?? false)
            && (sample.pitchRadians.map { abs($0 - config.pitchPeakRadians) < config.pitchBandRadians } ?? false)
        let dwell = fastPath ? config.strongDwellSeconds : config.minDwellSeconds

        if let first = firstPositiveAt,
           score >= config.triggerThreshold,
           date.timeIntervalSince(first) >= dwell {
            score = 0
            firstPositiveAt = nil
            onTrigger()
        }
    }

    // MARK: tick — empty-room decay (proximity pattern)

    public func tick(at date: Date) {
        // `lastFeedAt` is the geometric-decay reference, advanced by BOTH feed and
        // tick so the decay is applied exactly once across any feed/tick interleave.
        // Do NOT make tick skip this update (unlike RssiProximityEngine, whose
        // lastSampleAt is a stale-detector, not a decay clock): skipping it would
        // double-decay the next feed over the tick→feed interval.
        let dt = lastFeedAt.map { date.timeIntervalSince($0) } ?? 0
        lastFeedAt = date
        score = max(0, score * pow(config.decayPerSecond, dt))
        if score <= 0 { firstPositiveAt = nil }
    }
}
