import Foundation
import Darwin
import CoreGraphics

/// Raises display brightness when the show fires (so the BUSTED deterrent
/// is visible even though the owner keeps backlight at 0 as camouflage), and
/// restores the previous level on disarm. Uses the private DisplayServices
/// framework via dlopen/dlsym — reliable on Apple Silicon built-in displays;
/// every method is a silent no-op if the symbols cannot be resolved.
final class BrightnessController {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let getFn: GetFn?
    private let setFn: SetFn?
    private var savedBrightness: Float?

    init() {
        let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
            RTLD_LAZY)
        if let handle, let g = dlsym(handle, "DisplayServicesGetBrightness"),
           let s = dlsym(handle, "DisplayServicesSetBrightness") {
            getFn = unsafeBitCast(g, to: GetFn.self)
            setFn = unsafeBitCast(s, to: SetFn.self)
        } else {
            getFn = nil
            setFn = nil
            NSLog("Busted: DisplayServices unavailable, brightness control disabled")
        }
    }

    /// Save the current brightness (once) and blast to full. Idempotent across
    /// repeated triggers within one show (does not overwrite the saved value).
    func saveAndBlast() {
        guard let getFn, let setFn, savedBrightness == nil else {
            _ = setFn.map { $0(CGMainDisplayID(), 1.0) }
            return
        }
        var current: Float = 0
        if getFn(CGMainDisplayID(), &current) == 0 {
            savedBrightness = current
        }
        _ = setFn(CGMainDisplayID(), 1.0)
    }

    /// Restore the brightness saved at the first `saveAndBlast()` and re-arm
    /// for the next show. No-op if nothing was saved.
    func restore() {
        guard let setFn, let saved = savedBrightness else { return }
        _ = setFn(CGMainDisplayID(), saved)
        savedBrightness = nil
    }
}
