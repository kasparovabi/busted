import Foundation
import CoreBluetooth
import BustedCore

/// Built-in iPhone proximity detector via passive CoreBluetooth scan. Listens
/// for the paired iPhone's Continuity BLE advertisement; the "near" decision is
/// made entirely by `RssiProximityEngine` (BustedCore) from filtered RSSI, not
/// from mere "was it heard recently". `savedUUID` is only an identity filter;
/// the `CBPeripheral` never crosses the module boundary. iPhone-side requires
/// only Bluetooth-on — Continuity advertisements are emitted as long as the
/// link is alive. macOS Bluetooth TCC permission required; if denied, every
/// method is a silent no-op (mirrors BrightnessController/VolumeController).
final class PresenceMonitor: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    private let savedUUID: UUID
    private let engine: RssiProximityEngine

    private let queue = DispatchQueue(label: "com.busted.app.presence")
    private var central: CBCentralManager?
    private var tickTimer: DispatchSourceTimer?
    private(set) var isRunning = false

    /// Diagnostics passthroughs (read on `queue` in practice; future field
    /// debugging of IRK rotation / threshold tuning leans on these).
    var filteredRssi: Double { engine.filteredRssi }
    var proximityState: ProximityState { engine.state }

    /// `init?` returns nil if no valid UUID is saved → caller treats as "not
    /// paired yet, presence detection disabled". The decision engine wraps both
    /// callbacks so AppWiring keeps receiving them on the main actor, exactly as
    /// before.
    init?(savedUUID: String?,
          config: ProximityConfig,
          onAbsent: @escaping @Sendable () -> Void,
          onPresent: @escaping @Sendable () -> Void) {
        guard let savedUUID, let uuid = UUID(uuidString: savedUUID) else { return nil }
        self.savedUUID = uuid
        self.engine = RssiProximityEngine(
            config: config,
            onPresent: { DispatchQueue.main.async { onPresent() } },
            onAbsent: { DispatchQueue.main.async { onAbsent() } })
        super.init()
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.central = CBCentralManager(delegate: self, queue: self.queue,
                                            options: [CBCentralManagerOptionShowPowerAlertKey: false])
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in self?.engine.tick(at: Date()) }
            timer.resume()
            self.tickTimer = timer
            self.isRunning = true
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.central?.stopScan()
            self.central = nil
            self.tickTimer?.cancel()
            self.tickTimer = nil
            self.isRunning = false
        }
    }

    // MARK: CBCentralManagerDelegate (all on `queue`)

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            NSLog("Busted: Bluetooth disabled or not permitted, presence inactive")
            return
        }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        // Identity gate (UNCHANGED): only the paired iPhone's UUID. The earlier
        // name-fallback mistook other iPhones for 'mine' (seen in the field) and
        // produced false-positive disarms.
        guard peripheral.identifier == savedUUID else { return }
        // Validity gate (ported from PairingScanner): CoreBluetooth uses 127 as
        // "RSSI unavailable"; only feed plausible negative dBm to the engine.
        let r = RSSI.doubleValue
        guard r < 0, r > -127 else { return }
        engine.feed(rssi: r, at: Date())
    }
}
