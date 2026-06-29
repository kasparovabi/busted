import AppKit
import BustedCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var wiring: AppWiring!
    private var menu: MenuBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let demo = CommandLine.arguments.contains("--demo")
        wiring = AppWiring(demo: demo)
        menu = MenuBarController(wiring: wiring)
        wiring.runSelfTest()
        wiring.startBackgroundLoops()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
