import AppKit
import BustedCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var wiring: AppWiring!
    private var menu: MenuBarController!
    private var portfolioWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--portfolio-demo") || Bundle.main.bundleIdentifier == "com.kasparov.busted.portfolio" {
            NSApp.setActivationPolicy(.regular)
            let coordinator = ShowCoordinator()
            coordinator.stop()
            let view = VStack(spacing: 0) {
                Text("Portfolio preview · staged alert · camera and monitoring disabled")
                    .padding(12).frame(maxWidth: .infinity)
                ShowView(coordinator: coordinator, skipIntro: true, portfolio: true)
                Button("Close Preview") { NSApp.terminate(nil) }.padding(12)
            }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Busted — Portfolio Preview"
            window.contentView = NSHostingView(rootView: view)
            window.center()
            window.makeKeyAndOrderFront(nil)
            portfolioWindow = window
            return
        }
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
