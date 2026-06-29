import AppKit
import SwiftUI

/// Small always-on-top strip shown whenever the sentinel is armed:
/// "This workstation is monitored for security." Satisfies the visible-
/// notice requirement (spec §9). Click-through; never blocks hermes UI.
final class MonitoredBanner: @unchecked Sendable {
    private var window: NSWindow?

    func show() {
        DispatchQueue.main.async { [self] in
            guard window == nil, let screen = NSScreen.main else { return }
            let w = NSWindow(contentRect: .zero, styleMask: .borderless,
                             backing: .buffered, defer: false)
            // MANDATORY before any close(): a programmatic, ARC-held NSWindow
            // over-releases on close() if isReleasedWhenClosed is left true.
            w.isReleasedWhenClosed = false
            w.level = .statusBar
            w.isOpaque = false
            w.backgroundColor = .clear
            w.ignoresMouseEvents = true
            w.collectionBehavior = [.canJoinAllSpaces, .stationary]
            w.contentView = NSHostingView(rootView: BannerView())
            let size = NSSize(width: 360, height: 28)
            let origin = NSPoint(x: screen.frame.midX - size.width / 2,
                                 y: screen.frame.minY + 8)
            w.setFrame(NSRect(origin: origin, size: size), display: true)
            w.orderFrontRegardless()
            window = w
        }
    }

    func hide() {
        DispatchQueue.main.async { [self] in
            guard let w = window else { return }
            window = nil
            // Close inside a zero-duration NSAnimationContext completion so close()
            // lands after the CA commit, matching ShowPresenter teardown.
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0
                ctx.allowsImplicitAnimation = false
            }, completionHandler: {
                // Completion fires on the main runloop; assert isolation so the
                // main-actor close() call is warning-free under Swift 6.
                MainActor.assumeIsolated { w.close() }
            })
        }
    }
}

private struct BannerView: View {
    var body: some View {
        Text("🛡️ This workstation is monitored for security")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background(Capsule().fill(.black.opacity(0.7)))
    }
}
