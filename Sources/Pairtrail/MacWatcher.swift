import CoreBluetooth
import IOBluetooth
import TraceKit

@MainActor
final class MacWatcher: NSObject, @preconcurrency CBCentralManagerDelegate {
    private struct Observed {
        let device: IOBluetoothDevice
        let label: String
        let state: DeviceState
    }

    private var central: CBCentralManager?
    private var registration: IOBluetoothUserNotification?
    private var poll: Task<Void, Never>?
    private var active: [String: Observed] = [:]
    private var serial = 0
    private var sequence = 0
    private weak var session: Session?

    func start(_ session: Session) {
        self.session = session
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        central?.delegate = nil
        central = nil
        registration?.unregister()
        registration = nil
        poll?.cancel()
        poll = nil
        active.removeAll()
        session = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        switch central.state {
        case .poweredOn:
            guard poll == nil else { return }
            registration = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected))
            session?.status = "Watching connections reported by macOS"
            poll = Task { [weak self] in
                while !Task.isCancelled {
                    self?.refresh()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        case .unauthorized:
            session?.fail("Bluetooth access denied. Allow Pairtrail in System Settings → Privacy & Security → Bluetooth.")
        case .unsupported:
            session?.fail("Bluetooth is unavailable on this Mac. Open a PacketLogger trace instead.")
        case .poweredOff, .resetting:
            session?.fail("Bluetooth is off or resetting. Turn it on and choose Watch Mac again.")
        default:
            session?.status = "Waiting for Bluetooth access"
        }
    }

    @objc private func connected(_ token: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if token === registration { observe(device) }
    }

    private func refresh() {
        for record in active.values { observe(record.device) }
        for device in MacDevices.known() where device.isConnected() {
            if let key = device.addressString, active[key] == nil { observe(device) }
        }
    }

    private func observe(_ device: IOBluetoothDevice) {
        guard let key = device.addressString, let current = MacDevices.state(device) else { return }
        let old = active[key]
        if old == nil {
            guard current.connected else { return }
            serial += 1
        }
        let label = old?.label ?? "\(current.name.prefix(32)) · \(serial)"
        session?.append(current.changes(from: old?.state, label: label, sequence: &sequence))
        active[key] = current.connected ? Observed(device: device, label: label, state: current) : nil
    }
}
