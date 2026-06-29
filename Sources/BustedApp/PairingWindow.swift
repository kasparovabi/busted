import SwiftUI
import AppKit
import CoreBluetooth
import BustedCore

/// One-shot scan UI for pairing the user's iPhone. Opens a small window with
/// a "Pair" button → 10-second BLE scan → picks the strongest-RSSI peripheral
/// (assumed to be the iPhone held close to the Mac) → writes its identifier
/// and name to config.json (preserving other fields).
@MainActor
final class PairingWindow: NSObject, NSWindowDelegate, ObservableObject {
    @Published var status: String = "Bekliyor."
    @Published var isScanning: Bool = false
    @Published var paired: (name: String, uuid: String)? = nil

    private var window: NSWindow?
    private var scanner: PairingScanner?

    func show() {
        if window == nil {
            let view = PairingView(model: self)
            let hosting = NSHostingController(rootView: view)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 220),
                             styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.contentViewController = hosting
            w.title = "Pair iPhone"
            w.delegate = self
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            self.scanner?.stop()
            self.scanner = nil
            self.window = nil
        }
    }

    func startPairing() {
        isScanning = true
        status = "Bring your iPhone within 10cm of the Mac... (10s)"
        let s = PairingScanner { [weak self] result in
            DispatchQueue.main.async {
                self?.isScanning = false
                switch result {
                case .success(let p):
                    let name = p.name ?? "Bilinmeyen Cihaz"
                    self?.paired = (name: name, uuid: p.identifier.uuidString)
                    self?.status = "Paired: \(name)"
                    self?.saveToConfig(uuid: p.identifier.uuidString, name: p.name)
                case .failure(let err):
                    self?.status = "Pairing failed: \(err.localizedDescription)"
                }
                self?.scanner = nil
            }
        }
        s.start()
        scanner = s
    }

    private func saveToConfig(uuid: String, name: String?) {
        let url = EvidenceDirectory.url.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: url),
              var current = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            NSLog("Busted: could not read config.json, pairing not saved")
            return
        }
        current["iphonePeripheralUUID"] = uuid
        if let name { current["iphonePeripheralName"] = name }
        guard let newData = try? JSONSerialization.data(withJSONObject: current,
                                                        options: [.prettyPrinted, .sortedKeys]) else { return }
        try? newData.write(to: url, options: .atomic)
    }
}

private struct PairingView: View {
    @ObservedObject var model: PairingWindow

    var body: some View {
        VStack(spacing: 16) {
            Text("Bring your iPhone within 10cm of the Mac,\nthen tap 'Pair'.")
                .multilineTextAlignment(.center)
            Text(model.status).font(.caption).foregroundStyle(.secondary)
            Button(action: { model.startPairing() }) {
                Text(model.isScanning ? "Scanning..." : "Pair (10s)")
                    .frame(minWidth: 140)
            }
            .disabled(model.isScanning)
            .keyboardShortcut(.defaultAction)
            if let paired = model.paired {
                Divider()
                VStack(spacing: 4) {
                    Text("Paired:").font(.caption)
                    Text(paired.name).bold()
                    Text(paired.uuid.prefix(13) + "…").font(.caption2).foregroundStyle(.secondary)
                }
                Text("Restart the Mac or relaunch the agent to apply the change.")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(width: 380, height: 220)
    }
}

private final class PairingScanner: NSObject, CBCentralManagerDelegate {
    typealias Discovered = (name: String?, identifier: UUID)

    private let onResult: (Result<Discovered, Error>) -> Void
    private var central: CBCentralManager?
    private var bestRSSI: Int = -200
    private var bestPeripheral: CBPeripheral?
    private var timeoutWorkItem: DispatchWorkItem?

    init(onResult: @escaping (Result<Discovered, Error>) -> Void) {
        self.onResult = onResult
        super.init()
    }

    func start() {
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func stop() {
        central?.stopScan()
        central = nil
        timeoutWorkItem?.cancel()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            onResult(.failure(NSError(domain: "Busted", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Bluetooth is off or not permitted"])))
            return
        }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        let item = DispatchWorkItem { [weak self] in self?.timeout() }
        timeoutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: item)
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let r = RSSI.intValue
        guard r > -127, r < 0 else { return }
        if r > bestRSSI {
            bestRSSI = r
            bestPeripheral = peripheral
        }
    }

    private func timeout() {
        central?.stopScan()
        if let p = bestPeripheral {
            onResult(.success((name: p.name, identifier: p.identifier)))
        } else {
            onResult(.failure(NSError(domain: "Busted", code: -2,
                userInfo: [NSLocalizedDescriptionKey: "No nearby BLE device found"])))
        }
    }
}
