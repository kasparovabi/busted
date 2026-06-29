import Foundation

/// Raises the system output volume (and unmutes) when the show fires so the
/// siren is actually audible even though the owner zeroes / mutes output as
/// camouflage. Restores the previous volume + mute state on disarm. Uses
/// `NSAppleScript`'s public `set volume` / `get volume settings` verbs —
/// no entitlement required (global-scope verbs, not foreign-app scripting,
/// so Automation TCC is not triggered). Every method is a silent no-op if
/// AppleScript compilation or execution fails. Mirrors `BrightnessController`.
final class VolumeController {
    /// Target system output during the show. 70/100 paired with the siren
    /// player's 0→0.7 ramp gives effective ~0.49 of absolute max — firm but
    /// not painful (premortem P6).
    private static let blastVolume: Int = 70

    private var saved: (volume: Int, muted: Bool)?

    /// Save current (volume, muted) once, then set volume = blastVolume and
    /// unmute. Idempotent across repeated triggers within one show.
    func saveAndBlast() {
        if saved == nil {
            let v = readInt("output volume of (get volume settings)")
            let m = readBool("output muted of (get volume settings)") ?? false
            if let v {
                saved = (volume: v, muted: m)
            }
        }
        _ = run("set volume output volume \(Self.blastVolume) without output muted")
    }

    /// Restore the (volume, muted) saved at the first `saveAndBlast()`.
    /// No-op if nothing was saved.
    func restore() {
        guard let s = saved else { return }
        let mutedClause = s.muted ? "with" : "without"
        _ = run("set volume output volume \(s.volume) \(mutedClause) output muted")
        saved = nil
    }

    // MARK: NSAppleScript helpers (silent no-op on any failure)

    @discardableResult
    private func run(_ source: String) -> NSAppleEventDescriptor? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error != nil {
            NSLog("Busted: volume script error, ignoring: \(source)")
            return nil
        }
        return result
    }

    /// Coerce to UTF-8 text and parse — avoids brittle descriptorType branching.
    /// AppleScript's primitives all coerce cleanly to text.
    private func readInt(_ expr: String) -> Int? {
        guard let s = run(expr)?.coerce(toDescriptorType: typeUTF8Text)?.stringValue else {
            return nil
        }
        return Int(s)
    }

    private func readBool(_ expr: String) -> Bool? {
        guard let s = run(expr)?.coerce(toDescriptorType: typeUTF8Text)?.stringValue else {
            return nil
        }
        return s.lowercased() == "true"
    }
}
