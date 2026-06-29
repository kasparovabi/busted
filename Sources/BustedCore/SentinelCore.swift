import Foundation

/// The single decision authority. All inputs (manual, Telegram, monitors,
/// presence) funnel here. Time-based transitions are advanced by `tick()`
/// using the injected `Clock`, so behaviour is deterministic and testable.
///
/// Threading: callers must serialize access (the app uses one main-actor
/// dispatch). Marked `@unchecked Sendable` because mutation is externally
/// serialized; never call concurrently.
public final class SentinelCore: @unchecked Sendable {
    public private(set) var state: SentinelState = .disarmed

    private let clock: Clock
    private let show: ShowControlling
    private let notifier: Notifying
    private let evidence: EvidenceRecording
    private let timings: SentinelTimings

    private var armedAt: Date?
    private var showStartedAt: Date?
    private var cooldownStartedAt: Date?

    public init(clock: Clock, show: ShowControlling, notifier: Notifying,
                evidence: EvidenceRecording, timings: SentinelTimings = .default) {
        self.clock = clock
        self.show = show
        self.notifier = notifier
        self.evidence = evidence
        self.timings = timings
    }

    // MARK: Commands (highest priority)

    public func arm(source: String) {
        guard state == .disarmed else { return }
        state = .armed
        armedAt = clock.now()
        notifier.notifyText("🛡️ Busted armed (\(source)).")
    }

    public func disarm(source: String) {
        show.stopShow()
        let was = state
        state = .disarmed
        armedAt = nil
        showStartedAt = nil
        cooldownStartedAt = nil
        if was != .disarmed {
            notifier.notifyText("😴 Busted disarmed (\(source)).")
        }
    }

    // MARK: Intrusion input

    public func handleIntrusion(reason: TriggerReason, image: CapturedImage?) {
        let now = clock.now()
        switch state {
        case .disarmed:
            return
        case .armed:
            guard let armedAt, now.timeIntervalSince(armedAt) >= timings.grace else {
                return // grace period — owner is leaving
            }
            let event = evidence.record(reason: reason, image: image, at: now)
            state = .triggered
            state = .showing
            showStartedAt = now
            show.startShow(for: event)
            notifier.notifyIntrusion(event)
        case .triggered, .showing, .cooldown:
            // Show already running: keep recording evidence, add photo, no new show.
            _ = evidence.record(reason: reason, image: image, at: now)
            show.appendPhoto(image)
        }
    }

    // MARK: Time-driven transitions

    public func tick() {
        let now = clock.now()
        switch state {
        case .showing:
            if let s = showStartedAt, now.timeIntervalSince(s) >= timings.showDuration {
                state = .cooldown
                cooldownStartedAt = now
            }
        case .cooldown:
            if let c = cooldownStartedAt, now.timeIntervalSince(c) >= timings.cooldown {
                state = .armed
                armedAt = now // fresh grace after a cycle
                showStartedAt = nil
                cooldownStartedAt = nil
            }
        default:
            break
        }
    }
}
