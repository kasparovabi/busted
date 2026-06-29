import Foundation
import AppKit
import AVFoundation
import IOKit.hid
import BustedCore

/// Composition root: builds the object graph, runs the startup self-test
/// (premortem P7), drives `tick()`, wires monitors and the Telegram command
/// long-poll. One serial main-queue owner = the externally-serialized access
/// SentinelCore requires. P9: the Telegram bot token is read exclusively from
/// the Keychain via `Config.telegramToken`, never from config.json. Faz 3.0:
/// optional PresenceMonitor (iPhone BLE proximity) → auto-arm/auto-disarm.
@MainActor
final class AppWiring {
    let core: SentinelCore
    let evidence: EvidenceStore
    let banner = MonitoredBanner()
    private let telegram: TelegramBridge?
    private let http: URLSessionHTTPClient
    private var keyMon: KeyboardMouseMonitor!
    private var camMon: CameraMotionMonitor!
    private let presenter: ShowPresenter
    private var tickTimer: Timer?
    private var purgeTimer: Timer?
    private var pollTask: Task<Void, Never>?
    private var lastUpdateID: Int64 = 0
    private var presenceMonitor: PresenceMonitor?
    private(set) var armed = false
    /// True while the current arm session has no live instant keyboard/mouse
    /// path (Input Monitoring denied/revoked). MenuBarController reflects this
    /// in the status title so the degradation is visible, not only via Telegram.
    private(set) var instantPathDegraded = false
    /// Fires after arm/disarm (menu OR Telegram OR iPhone presence).
    /// MenuBarController hooks `refreshTitle()` to it. AppWiring is `@MainActor`,
    /// so this property and its calls are MainActor-isolated; the closure runs on MainActor.
    var onStateChanged: (() -> Void)?

    init(demo: Bool) {
        let realClock = SystemClock()
        let dir = EvidenceDirectory.url
        let config = AppWiring.loadConfig(dir: dir)
        self.evidence = EvidenceStore(directory: dir, clock: realClock,
                                      retentionDays: config?.evidenceRetentionDays ?? 14)
        let sirenURL = Bundle.main.url(forResource: "siren", withExtension: "mp3")
        // Optional real jumpscare clip; first matching extension wins. Drop a file
        // named jumpscare.<ext> into Resources/ to enable the fullscreen video.
        let jumpscareURL = ["mp4", "mov", "m4v"]
            .lazy
            .compactMap { Bundle.main.url(forResource: "jumpscare", withExtension: $0) }
            .first
        self.presenter = ShowPresenter(sirenURL: sirenURL, jumpscareVideoURL: jumpscareURL)

        let httpClient = URLSessionHTTPClient()
        self.http = httpClient
        if let config, let token = Config.telegramToken(from: KeychainSecretStore()) {
            self.telegram = TelegramBridge(http: httpClient, token: token,
                                           ownerChatID: config.ownerChatID)
        } else {
            self.telegram = nil
        }
        let notifier: Notifying = telegram ?? NullNotifier()
        let timings = SentinelTimings(
            grace: TimeInterval(config?.graceSeconds ?? 10),
            showDuration: SentinelTimings.default.showDuration,
            cooldown: SentinelTimings.default.cooldown)
        self.core = SentinelCore(clock: realClock, show: presenter,
                                 notifier: notifier, evidence: evidence,
                                 timings: timings)

        let capturedCore = self.core
        self.keyMon = KeyboardMouseMonitor { reason in
            DispatchQueue.main.async { capturedCore.handleIntrusion(reason: reason, image: nil) }
        }
        self.camMon = CameraMotionMonitor(attentionConfig: config?.attentionConfig ?? .default) { img in
            DispatchQueue.main.async { capturedCore.handleIntrusion(reason: .camera, image: img) }
        }

        if let config,
           let presence = PresenceMonitor(
               savedUUID: config.iphonePeripheralUUID,
               config: config.proximityConfig,
               onAbsent: { [weak self] in
                   Task { @MainActor in self?.handlePresenceAbsent() }
               },
               onPresent: { [weak self] in
                   Task { @MainActor in self?.handlePresencePresent() }
               }) {
            self.presenceMonitor = presence
            NSLog("Busted: presence engine active (UUID paired)")
        } else {
            NSLog("Busted: presence off (no/invalid UUID)")
        }

        if demo { runDemo() }
    }

    func arm(source: String) {
        guard !armed else { return }
        armed = true
        core.arm(source: source)
        keyMon.start(); camMon.start(); banner.show()
        // Instant keyboard/mouse trigger needs a live CGEventTap, which needs
        // Input Monitoring permission. If the path is dead/denied at arm time,
        // warn the user (Telegram + menu bar) so they don't trust a guard that
        // only has the camera. The startup runSelfTest is one-shot; this catches
        // permission revoked after launch. Warn once per arm transition (no spam).
        // isHealthy = the CGEventTap was actually created and is enabled — the
        // ground truth that the instant path works (keyMon.start() above creates
        // it synchronously). We deliberately do NOT also gate on IOHIDCheckAccess:
        // for an ad-hoc / dev-signed LaunchAgent it can return .unknown/.denied
        // even when the tap is live, producing a false "izin yok" warning.
        let instantPathHealthy = keyMon.isHealthy
        instantPathDegraded = !instantPathHealthy
        if !instantPathHealthy {
            let msg = "⚠️ Busted: Input Monitoring not granted. Instant keyboard/mouse trigger is off, camera only."
            NSLog(msg)
            telegram?.notifyText(msg)
        }
        evidence.purgeExpired()
        onStateChanged?()
    }

    func disarm(source: String) {
        armed = false
        instantPathDegraded = false
        core.disarm(source: source)
        keyMon.stop(); camMon.stop(); banner.hide()
        onStateChanged?()
    }

    func startBackgroundLoops() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.core.tick()
        }
        purgeTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            self?.evidence.purgeExpired()
        }
        evidence.purgeExpired()
        guard let telegram else {
            presenceMonitor?.start()
            return
        }
        let capturedTelegram = telegram
        let capturedHttp = http
        pollTask = Task { [weak self] in
                await capturedTelegram.registerCommands()
            while !Task.isCancelled {
                await capturedTelegram.flushQueue()
                let offset: Int64 = await MainActor.run {
                    self?.lastUpdateID ?? 0
                }
                if let resp = try? await capturedHttp.get(
                    "https://api.telegram.org/bot\(capturedTelegram.tokenForPolling)/getUpdates?timeout=25&offset=\(offset + 1)") {
                    if let maxID = TelegramBridge.maxUpdateID(body: resp.body) {
                        await MainActor.run { self?.lastUpdateID = maxID }
                    }
                    let ownerID = capturedTelegram.ownerChatIDForPolling
                    for parsed in TelegramBridge.parseCommands(body: resp.body, ownerChatID: ownerID) {
                        await MainActor.run { self?.handle(parsed.command) }
                    }
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        presenceMonitor?.start()
    }

    private func handle(_ command: TelegramCommand) {
        switch command {
        case .arm: arm(source: "telegram")
        case .disarm: disarm(source: "telegram")
        case .stopShow: presenter.stopShow()
        case .siren: core.handleIntrusion(reason: .power, image: nil)
        case .photo:
            let img = camMon.snapshotJPEG().map(CapturedImage.init(jpegData:))
            core.handleIntrusion(reason: .camera, image: img)
        case .status: telegram?.notifyText("Status: \(armed ? "🛡️ armed" : "😴 off")")
        case .gallery: telegram?.notifyText("Gallery: open the Wall of Shame from the menu bar.")
        }
    }

    private func handlePresenceAbsent() {
        guard !armed else { return }
        // SentinelCore.arm already emits the user-visible "🛡️ Busted devrede
        // (iphone-uzak)." Telegram message; no need to duplicate (Faz 3.0.1
        // field fix: an earlier review suggestion was wrong in practice,
        // two consecutive messages were annoying).
        arm(source: "iphone-uzak")
    }

    private func handlePresencePresent() {
        guard armed else { return }
        disarm(source: "iphone-yakin")
    }

    /// Startup self-test (premortem P7): warn if a capability is missing.
    func runSelfTest() {
        var problems: [String] = []
        if AVCaptureDevice.authorizationStatus(for: .video) == .denied {
            problems.append("kamera izni")
        }
        // NOTE: no IOHIDCheckAccess Input-Monitoring check here. At startup the
        // CGEventTap does not exist yet (it's created on arm()), and for an
        // ad-hoc/dev-signed LaunchAgent IOHIDCheckAccess is unreliable. The
        // authoritative check is arm()'s keyMon.isHealthy, which reports whether
        // the tap actually came up — that drives the (debounced) degraded warning.
        if telegram == nil { problems.append("Telegram token/owner setting") }
        if !problems.isEmpty {
            let msg = "⚠️ Busted sakat: \(problems.joined(separator: ", ")) yok"
            NSLog(msg); telegram?.notifyText(msg)
        }
    }

    private func runDemo() {
        presenter.startShow(for: IntrusionEvent(timestamp: Date(), reason: .camera, imagePath: nil))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [presenter] in presenter.stopShow() }
    }

    private static func loadConfig(dir: URL) -> Config? {
        let url = dir.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Config.decode(from: data)
    }
}

struct SystemClock: Clock { func now() -> Date { Date() } }
struct NullNotifier: Notifying {
    func notifyIntrusion(_ event: IntrusionEvent) {}
    func notifyText(_ text: String) { NSLog("Busted: \(text)") }
}
