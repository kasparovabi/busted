import AppKit
import SwiftUI
import AVFoundation
import BustedCore

/// Hosts the fullscreen show in a borderless screen-saver-level window across
/// all screens, with a gradually rising/falling siren (premortem P6 — never
/// instant-max; never anything that pushes someone to yank power/lid).
final class ShowPresenter: ShowControlling, @unchecked Sendable {
    private var windows: [NSWindow] = []
    private var coordinators: [ShowCoordinator] = []
    /// Bumped on every `startShow`. A teardown that captures an older value
    /// aborts so a stale `stopShow` can never close a newer show's windows.
    private var showGeneration = 0
    private var player: AVAudioPlayer?
    private var fadeTimer: Timer?
    private var autoSilenceTimer: Timer?
    private let brightness = BrightnessController()
    private let volume = VolumeController()
    private let sirenURL: URL?
    private let jumpscareVideoURL: URL?

    // Standalone fullscreen jumpscare video, played BEFORE the comedic show.
    private var jumpscareWindow: NSWindow?
    private var jumpscarePlayer: AVPlayer?
    private var jumpscareEndObserver: NSObjectProtocol?
    private var jumpscareFallback: Timer?

    /// `sirenURL`: bundled looping siren mp3 (Resources/siren.mp3).
    /// `jumpscareVideoURL`: optional bundled jumpscare clip (Resources/jumpscare.mp4).
    /// When present it plays fullscreen with its own audio, then the comedic show
    /// runs; when absent the show opens with the built-in SwiftUI glyph jumpscare.
    init(sirenURL: URL?, jumpscareVideoURL: URL?) {
        self.sirenURL = sirenURL
        self.jumpscareVideoURL = jumpscareVideoURL
    }

    func startShow(for event: IntrusionEvent) {
        DispatchQueue.main.async { [self] in
            showGeneration += 1
            let generation = showGeneration
            brightness.saveAndBlast()
            volume.saveAndBlast()
            // Pre-teardown of any prior show goes through the same guarded path.
            tearDownWindows(generation: generation)
            teardownJumpscare()
            MainActor.assumeIsolated {
                if let url = jumpscareVideoURL {
                    // Play the real video first; the SwiftUI show (with its glyph
                    // intro skipped) opens only once the clip ends. The video
                    // carries its own scream, so the siren starts afterward with a
                    // gradual ramp instead of the sharp P6-exception burst.
                    playJumpscareVideo(url: url, generation: generation) { [weak self] in
                        guard let self else { return }
                        MainActor.assumeIsolated {
                            self.presentShowWindows(generation: generation, skipIntro: true)
                            self.startSiren(generation: generation, sharpOnset: false)
                        }
                    }
                } else {
                    presentShowWindows(generation: generation, skipIntro: false)
                    startSiren(generation: generation, sharpOnset: true)
                }
            }
        }
    }

    @MainActor
    private func presentShowWindows(generation: Int, skipIntro: Bool) {
        guard generation == showGeneration else { return }
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                             backing: .buffered, defer: false)
            // MANDATORY before any close(): a programmatic, ARC-held NSWindow
            // over-releases on close() if isReleasedWhenClosed is left true.
            w.isReleasedWhenClosed = false
            w.level = .screenSaver
            w.isOpaque = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.ignoresMouseEvents = false
            let coordinator = ShowCoordinator()
            w.contentView = NSHostingView(
                rootView: ShowView(coordinator: coordinator, skipIntro: skipIntro))
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            windows.append(w)
            coordinators.append(coordinator)
        }
    }

    // MARK: Jumpscare video (standalone, plays before the show)

    @MainActor
    private func playJumpscareVideo(url: URL, generation: Int,
                                    then completion: @escaping () -> Void) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            completion(); return
        }
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .screenSaver
        w.backgroundColor = .black
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.ignoresMouseEvents = false

        let container = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        let player = AVPlayer(url: url)
        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.frame = container.bounds
        playerLayer.videoGravity = .resizeAspectFill // fill the screen for impact
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        container.layer?.addSublayer(playerLayer)
        w.contentView = container
        w.setFrame(screen.frame, display: true)
        w.orderFrontRegardless()
        jumpscareWindow = w
        jumpscarePlayer = player

        // Idempotent handoff: first of {video ended, fallback timeout} wins.
        // Re-entry is harmless because teardownJumpscare() nils jumpscareWindow.
        let finish: () -> Void = { [weak self] in
            guard let self, generation == self.showGeneration,
                  self.jumpscareWindow != nil else { return }
            self.teardownJumpscare()
            completion()
        }
        jumpscareEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem,
            queue: .main) { _ in finish() }
        // Hard fallback so a missing end-notification can never strand the show.
        jumpscareFallback = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: false) { _ in finish() }
        player.play()
    }

    private func teardownJumpscare() {
        if let obs = jumpscareEndObserver {
            NotificationCenter.default.removeObserver(obs)
            jumpscareEndObserver = nil
        }
        jumpscareFallback?.invalidate(); jumpscareFallback = nil
        jumpscarePlayer?.pause(); jumpscarePlayer = nil
        jumpscareWindow?.orderOut(nil)
        jumpscareWindow?.close()
        jumpscareWindow = nil
    }

    func appendPhoto(_ image: CapturedImage?) { /* photo already logged by core/evidence */ }

    func stopShow() {
        DispatchQueue.main.async { [self] in
            let generation = showGeneration
            autoSilenceTimer?.invalidate()
            brightness.restore()
            volume.restore()
            fadeSirenOut()
            teardownJumpscare()
            tearDownWindows(generation: generation)
        }
    }

    // MARK: Siren (gradual)

    private func startSiren(generation: Int, sharpOnset: Bool) {
        guard let sirenURL, let p = try? AVAudioPlayer(contentsOf: sirenURL) else { return }
        p.numberOfLoops = -1
        player = p
        fadeTimer?.invalidate()
        if sharpOnset {
            // No video jumpscare: the siren itself is the scare, so it starts at
            // full volume to match the visual pop. Deliberate, brief exception to
            // premortem P6 (which forbids an instant-max siren so nobody panics
            // and yanks the lid/power) — held only ~1.2s, then eased down to the
            // steady firm-but-not-painful 0.7 the rest of the show runs at.
            p.volume = 1.0
            p.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, generation == self.showGeneration, let p = self.player else { return }
                self.fadeTimer?.invalidate()
                self.fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
                    let v = max(0.7, p.volume - 0.03)
                    p.volume = v
                    if v <= 0.7 { t.invalidate() }
                }
            }
        } else {
            // Video jumpscare already delivered the shock; honor P6 fully and
            // ramp the ongoing siren up gradually from silence to the steady 0.7.
            p.volume = 0.0
            p.play()
            fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { t in
                let v = min(0.7, p.volume + 0.05)
                p.volume = v
                if v >= 0.7 { t.invalidate() }
            }
        }
        autoSilenceTimer?.invalidate()
        autoSilenceTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            self?.fadeSirenOut()
        }
    }

    private func fadeSirenOut() {
        guard let p = player else { return }
        fadeTimer?.invalidate()
        var v = p.volume
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] t in
            v = max(0, v - 0.07)
            p.volume = v
            if v <= 0 { p.stop(); self?.player = nil; t.invalidate() }
        }
    }

    /// Single-flight, animation-safe window teardown. Must run on the main queue.
    /// Captures the windows locally, clears the arrays, signals each coordinator
    /// to cancel its SwiftUI flash animation, then closes inside a zero-duration
    /// `NSAnimationContext` completion handler so `close()` lands after the CA
    /// commit (no live `_NSWindowTransformAnimation` during teardown).
    private func tearDownWindows(generation: Int) {
        // Stale teardown: a newer show started after this block was enqueued.
        guard generation == showGeneration else { return }
        let captured = windows
        windows.removeAll()
        coordinators.forEach { $0.stop() }
        coordinators.removeAll()
        guard !captured.isEmpty else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
        }, completionHandler: {
            // The completion fires on the main runloop; assert that isolation so
            // the main-actor close() call is warning-free under Swift 6.
            MainActor.assumeIsolated { captured.forEach { $0.close() } }
        })
    }
}
