import CoreBluetooth
import IOBluetooth
import TraceKit

@MainActor
final class MacWatcher: NSObject, @preconcurrency CBCentralManagerDelegate {
    private struct Observed {
        let device: IOBluetoothDevice
        let label: String
        var paired: Bool
        var encrypted: Bool?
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
        for (key, record) in active where !record.device.isConnected() {
            emit(record.label, "Disconnected", "macOS no longer reports this connection.")
            active[key] = nil
        }
        for case let device as IOBluetoothDevice in IOBluetoothDevice.pairedDevices() ?? [] {
            if device.isConnected() { observe(device) }
        }
        for record in active.values where !record.paired { observe(record.device) }
    }

    private func observe(_ device: IOBluetoothDevice) {
        guard let key = device.addressString, device.isConnected() else { return }
        let paired = device.isPaired()
        let mode = device.getEncryptionMode()
        let encrypted: Bool? = mode <= 2 ? mode != 0 : nil
        if var previous = active[key] {
            if paired != previous.paired {
                emit(previous.label, paired ? "Pairing saved" : "Pairing no longer listed",
                     "macOS changed the saved pairing state. It does not reveal the pairing method.")
            }
            if encrypted != previous.encrypted, let encrypted {
                let review = previous.encrypted == true && !encrypted
                emit(previous.label, encrypted ? "Encryption reported on" : "Encryption reported off",
                     "The macOS baseband encryption reading changed. Confirm the timing with a controller trace.",
                     review ? .review : .info, review ? "Check for a later return to encryption before sharing sensitive data." : nil)
            }
            previous.encrypted = encrypted
            previous.paired = paired
            active[key] = previous
            return
        }
        serial += 1
        let shortName = (device.name ?? "").filter { !$0.isNewline && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }.prefix(32)
        let label = "\(shortName.isEmpty ? "Device" : String(shortName)) · \(serial)"
        active[key] = Observed(device: device, label: label, paired: paired, encrypted: encrypted)
        let state = encrypted == true ? "on" : (encrypted == false ? "off" : "unknown")
        emit(label, paired ? "Connected · pairing saved" : "Connected · no saved pairing",
             "macOS reports baseband encryption \(state). This first sample can precede authentication. Use a trace for pairing details.")
    }

    private func emit(_ label: String, _ title: String, _ detail: String,
                      _ level: Level = .info, _ advice: String? = nil) {
        sequence += 1
        session?.append([Event(sequence, Date(), label, "Mac", title, detail, level, advice)])
    }
}
