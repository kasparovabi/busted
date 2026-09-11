import SwiftUI
import AppKit
import Combine

enum ShowPhase { case jumpscare, caught, selfDestruct, joke, reveal }

/// Stop coordinator owned by `ShowPresenter`, one per show window. Setting
/// `stopped = true` tells the live `ShowView` to cancel its `repeatForever`
/// flash animation BEFORE the window is closed, so no `_NSWindowTransformAnimation`
/// is in flight during AppKit teardown (latent SIGSEGV fix, spec crash §T6).
final class ShowCoordinator: ObservableObject {
    @Published var stopped = false
    func stop() { stopped = true }
}

/// Four-phase show. Timeline: 0–1s JUMPSCARE (sudden fullscreen pop + sharp
/// audio burst, added to deter coworkers troll-triggering the guard), then the
/// comedic 1–3s caught, 3–5s fake self-destruct, 5–7s obvious JOKE reveal, 7s+
/// steady "monitored" message. Nothing is ever actually destroyed. The captured
/// photo is NEVER displayed here (Faz 1.9 KVKK): it is recorded to shame/ and
/// sent only to the owner via Telegram.
///
/// Drop a `Resources/jumpscare.png` into the bundle to replace the default glyph
/// with your own scare image (shown fullscreen). No code change needed.
struct ShowView: View {
    @ObservedObject var coordinator: ShowCoordinator
    /// When true the SwiftUI glyph intro is skipped (a real jumpscare video
    /// already played in `ShowPresenter`), so the show opens straight at `.caught`.
    let skipIntro: Bool
    let portfolio: Bool
    @State private var phase: ShowPhase
    @State private var countdown = 5
    @State private var flash = false
    /// Jumpscare "punch": flips from the pre-pop state (small/black) to the
    /// full-screen scare via a snappy spring. NOT a repeatForever animation, so
    /// it settles and leaves nothing live for AppKit teardown.
    @State private var bam = false

    init(coordinator: ShowCoordinator, skipIntro: Bool = false, portfolio: Bool = false) {
        self.coordinator = coordinator
        self.skipIntro = skipIntro
        self.portfolio = portfolio
        _phase = State(initialValue: skipIntro ? .caught : .jumpscare)
    }

    /// Optional user-supplied scare image (Resources/jumpscare.png). Loaded once.
    private static let jumpscareImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "jumpscare", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    private var background: Color {
        switch phase {
        case .jumpscare: return bam ? .red : .black
        case .caught:    return .red
        default:         return .black
        }
    }

    var body: some View {
        ZStack {
            background.opacity(flash ? 1.0 : 0.82).ignoresSafeArea()

            if phase == .jumpscare, let ns = Self.jumpscareImage {
                Image(nsImage: ns).resizable().scaledToFill().ignoresSafeArea()
                    .scaleEffect(bam ? 1.0 : 1.3)
                    .opacity(bam ? 1.0 : 0.0)
            }

            VStack(spacing: 24) {
                switch phase {
                case .jumpscare:
                    if Self.jumpscareImage == nil {
                        Text("👹").font(.system(size: 340))
                            .scaleEffect(bam ? 1.15 : 0.35)
                            .rotationEffect(.degrees(bam ? 4 : -4))
                        Text("BUSTED").font(.system(size: 64, weight: .black))
                            .foregroundStyle(.white).opacity(bam ? 1 : 0)
                    }
                case .caught:
                    Text("BUSTED! 📸").font(.system(size: 96, weight: .black))
                        .foregroundStyle(.white)
                    Text(portfolio ? "Staged alert preview. No camera or monitoring is active." : "This Mac is watching you.").font(.title).foregroundStyle(.white)
                case .selfDestruct:
                    Text("⚠️ SYSTEM SELF-DESTRUCT")
                        .font(.system(size: 60, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.red)
                    Text("\(countdown)")
                        .font(.system(size: 160, weight: .black, design: .monospaced))
                        .foregroundStyle(.red)
                case .joke:
                    Text("😄 JUST KIDDING!").font(.system(size: 110, weight: .black))
                        .foregroundStyle(.green)
                    Text("The Mac is fine. You, however, are on camera.")
                        .font(.title).foregroundStyle(.white)
                case .reveal:
                    Text("This workstation is monitored for security.\nPlease don't touch the screen. Have a good one 👋")
                        .multilineTextAlignment(.center)
                        .font(.title2).foregroundStyle(.white)
                }
            }.padding(60)
        }
        .onAppear { runTimeline() }
        .onChange(of: coordinator.stopped) {
            if coordinator.stopped { stopFlash() }
        }
    }

    private func runTimeline() {
        guard !coordinator.stopped else { return }
        if skipIntro {
            enterCaught()
            return
        }
        // Jumpscare punch: snap from the small/black pre-pop into the full scare.
        // A non-repeating spring → it settles, nothing live to tear down.
        withAnimation(.spring(response: 0.12, dampingFraction: 0.45)) { bam = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard !coordinator.stopped else { return }
            enterCaught()
        }
    }

    private func enterCaught() {
        phase = .caught
        withAnimation(.easeInOut(duration: 0.25).repeatForever()) { flash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            phase = .selfDestruct
            tickCountdown()
        }
    }

    /// Cancel the `repeatForever` flash by snapping `flash` to a static value
    /// with `withAnimation(nil)`. Leaves no live window-level animation for
    /// AppKit to tear down when the window closes.
    private func stopFlash() {
        withAnimation(nil) { flash = false }
    }

    private func tickCountdown() {
        guard phase == .selfDestruct else { return }
        if countdown <= 2 { phase = .joke
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { phase = .reveal }
            return
        }
        countdown -= 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { tickCountdown() }
    }
}
