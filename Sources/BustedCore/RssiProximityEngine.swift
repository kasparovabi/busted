import Foundation

/// Three-state proximity engine over a 1-D Kalman-filtered RSSI stream.
///
/// The asymmetric-cost invariant is the whole point. `onPresent` (= disarm,
/// dangerous) is HARD to fire: it requires filtered RSSI >= enter, sustained
/// for >= `presentConfirmSeconds` AND >= `minPresentSamples` above-enter
/// samples. `onAbsent` (= arm, safe) absorbs macOS BLE stack gaps via grace
/// and a double-grace stack-drop path. A far phone can never disarm.
///
/// Time is injected per call via `at: Date` (no Clock dependency); the adapter
/// passes `Date()`, tests pass synthetic dates.
public final class RssiProximityEngine: @unchecked Sendable {
    private let config: ProximityConfig
    private let onPresent: @Sendable () -> Void
    private let onAbsent: @Sendable () -> Void

    /// Internal sustained-presence guard (NOT config): a confirm window must
    /// contain at least this many above-enter samples. One or two lucky spikes
    /// cannot fill the window even if the time elapses.
    private let minPresentSamples = 3

    public private(set) var state: ProximityState = .absent
    public private(set) var filteredRssi: Double = 0

    // Kalman state.
    private var x: Double = 0          // filtered estimate (dBm)
    private var p: Double = 0          // estimate covariance
    private var initialized = false

    // State-machine fields.
    private var firstAboveEnterAt: Date?
    private var aboveEnterSampleCount: Int = 0
    private var graceStartedAt: Date?
    private var lastSampleAt: Date?

    public init(config: ProximityConfig,
                onPresent: @escaping @Sendable () -> Void,
                onAbsent: @escaping @Sendable () -> Void) {
        self.config = config
        self.onPresent = onPresent
        self.onAbsent = onAbsent
    }

    // MARK: Kalman (1-D constant-position)

    private func kalmanUpdate(_ z: Double) {
        if !initialized {
            x = z
            p = config.kalmanR
            initialized = true
        } else {
            let pPred = p + config.kalmanQ
            let k = pPred / (pPred + config.kalmanR)
            x = x + k * (z - x)
            p = (1 - k) * pPred
        }
        filteredRssi = x
    }

    // MARK: feed — called on every matching didDiscover

    public func feed(rssi: Double, at date: Date) {
        kalmanUpdate(rssi)
        lastSampleAt = date

        let f = filteredRssi
        if f >= config.enterThresholdDbm {
            if firstAboveEnterAt == nil {
                firstAboveEnterAt = date
                aboveEnterSampleCount = 1
            } else {
                aboveEnterSampleCount += 1
            }
            if (state == .absent || state == .weakSignal),
               let first = firstAboveEnterAt,
               date.timeIntervalSince(first) >= config.presentConfirmSeconds,
               aboveEnterSampleCount >= minPresentSamples {
                state = .present
                graceStartedAt = nil
                onPresent()
            }
        } else if f >= config.exitThresholdDbm {
            // STICKY BAND (exit <= f < enter): genuine hysteresis. The above-enter
            // run is broken so reset the confirm window, but DO NOT change state —
            // a present phone stays present until the signal drops clearly below
            // exit. This keeps a present owner whose phone dips into the band
            // (noise / pocket / drawer on the same desk) from spuriously arming.
            firstAboveEnterAt = nil
            aboveEnterSampleCount = 0
        } else {
            // f < exit: clearly far → begin leaving if present.
            firstAboveEnterAt = nil
            aboveEnterSampleCount = 0
            if state == .present {
                state = .weakSignal
                graceStartedAt = date
            }
        }
    }

    // MARK: tick — called from the adapter's 1 s timer

    public func tick(at date: Date) {
        switch state {
        case .weakSignal:
            if graceStartedAt == nil { graceStartedAt = date }
            if let start = graceStartedAt,
               date.timeIntervalSince(start) >= config.absentGraceSeconds {
                state = .absent
                // Kalman reset: a returning owner re-seeds from a fresh sample;
                // stale filtered history is discarded (safe direction).
                initialized = false
                onAbsent()
            }
        case .present:
            // STACK-DROP path: present but no fresh sample for a full grace →
            // drop to weakSignal (NOT absent), restarting grace → double grace.
            if let last = lastSampleAt,
               date.timeIntervalSince(last) >= config.absentGraceSeconds {
                state = .weakSignal
                graceStartedAt = date
                // Clear the stale confirm window: recovery from a stack-drop must
                // re-earn the sustained guard, not re-present on a single sample.
                firstAboveEnterAt = nil
                aboveEnterSampleCount = 0
            }
        case .absent:
            break  // only feed() leaves absent
        }
    }
}
