import Foundation
import CoreGraphics
import BustedCore

/// Global low-level keyboard/mouse listener. Any keyDown / mouse move / click /
/// scroll fires `onActivity(reason)`. Self-heals if macOS disables the tap
/// (`kCGEventTapDisabledByTimeout`), per premortem P4.
///
/// Threading: must be created and have `start()`/`stop()` called on the main
/// thread (the tap runs on the main run loop). Callers serialize access; do
/// not use concurrently.
final class KeyboardMouseMonitor {
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let onActivity: (TriggerReason) -> Void

    init(onActivity: @escaping (TriggerReason) -> Void) {
        self.onActivity = onActivity
    }

    deinit {
        // The live CGEventTap holds an unretained pointer back to self; if we
        // are deallocated without stop(), the next event would fire on a
        // dangling pointer. Tear the tap down defensively.
        if tap != nil { stop() }
    }

    func start() {
        installTap()
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        tap = nil
        runLoopSource = nil
    }

    private func installTap() {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue)

        let callback: CGEventTapCallBack = { _, type, _, refcon in
            guard let refcon else { return nil }
            let monitor = Unmanaged<KeyboardMouseMonitor>
                .fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = monitor.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return nil
            }
            let reason: TriggerReason = (type == .keyDown) ? .keyboard : .mouse
            monitor.onActivity(reason)
            return nil // listen-only: do not consume the event
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .listenOnly, eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("Busted: CGEventTap creation failed, Input Monitoring permission required")
            return
        }
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    /// True once the CGEventTap was successfully created — which only succeeds
    /// when Input Monitoring is granted. We intentionally do NOT also check
    /// `CGEvent.tapIsEnabled` here: immediately after `tapEnable(true)` (e.g. the
    /// synchronous health check in AppWiring.arm() right after start()) that can
    /// still report false until the run loop processes the enable, producing a
    /// spurious "izin yok" warning even though the tap is live and events flow
    /// fine. A non-nil tap is the stable "permission granted / path up" signal;
    /// a transient disable-by-timeout is re-enabled by the self-heal in the tap
    /// callback.
    var isHealthy: Bool { tap != nil }
}
