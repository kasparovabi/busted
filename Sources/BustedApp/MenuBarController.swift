import AppKit
import SwiftUI

/// Menu-bar UI: manual arm/disarm switch, status, gallery & permission
/// shortcuts (spec §5) + Faz 3.0 iPhone pairing. Uses NSStatusItem for
/// broad macOS compatibility.
@MainActor
final class MenuBarController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let wiring: AppWiring
    private lazy var gallery = GalleryWindow(store: wiring.evidence)
    private lazy var pairing = PairingWindow()

    /// Brand glyph for the menu bar, rendered as a template so it adapts to
    /// light and dark menu bars. nil when the bundled asset is missing (e.g.
    /// `swift run` without the .app), and we fall back to emoji titles.
    /// The menu bar always shows the BUSTED wordmark. Disarmed: a monochrome
    /// template that tints to the menu bar, quiet but the brand (and the warning)
    /// stays up. Armed: the same wordmark in red, so the menu bar turns red while
    /// Busted is watching. nil → text fallback (e.g. `swift run`, no .app bundle).
    private let wordmarkMono: NSImage? = MenuBarController.loadWordmark("MenuBarBusted", template: true)
    private let wordmarkRed: NSImage? = MenuBarController.loadWordmark("MenuBarBustedRed", template: false)

    private static func loadWordmark(_ name: String, template: Bool) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        let h: CGFloat = 13
        img.size = NSSize(width: h * img.size.width / img.size.height, height: h)
        img.isTemplate = template
        return img
    }

    init(wiring: AppWiring) {
        self.wiring = wiring
        super.init()
        refreshTitle()
        let menu = NSMenu()
        menu.addItem(withTitle: "Arm / Disarm", action: #selector(toggle),
                     keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Wall of Shame…", action: #selector(openGallery),
                     keyEquivalent: "").target = self
        menu.addItem(withTitle: "Pair iPhone…", action: #selector(openPairing),
                     keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open Permissions (Settings)…", action: #selector(openSettings),
                     keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q")
        item.menu = menu
        wiring.onStateChanged = { [weak self] in self?.refreshTitle() }
    }

    @objc private func toggle() {
        if wiring.armed { wiring.disarm(source: "menu") }
        else { wiring.arm(source: "menu") }
    }
    @objc private func openGallery() { gallery.show() }
    @objc private func openPairing() { pairing.show() }
    @objc private func openSettings() {
        NSWorkspace.shared.open(URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
    private func refreshTitle() {
        guard let button = item.button else { return }
        if wiring.armed {
            if let wordmarkRed {
                button.image = wordmarkRed
                button.imagePosition = .imageLeading
                button.title = wiring.instantPathDegraded ? " ⚠️" : ""
            } else {
                button.image = nil
                button.title = wiring.instantPathDegraded ? "🔴 BUSTED ⚠️" : "🔴 BUSTED"
            }
        } else {
            if let wordmarkMono {
                button.image = wordmarkMono
                button.imagePosition = .imageOnly
                button.title = ""
            } else {
                button.image = nil
                button.title = "BUSTED"
            }
        }
    }
}
