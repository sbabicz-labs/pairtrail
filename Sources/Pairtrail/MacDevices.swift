import CoreBluetooth
import CryptoKit
import IOBluetooth
import TraceKit

@MainActor
final class MacDevices: NSObject, @preconcurrency CBCentralManagerDelegate {
    private var radio: CBManagerState = .unknown
    private var result: IOReturn?

    // HCI connection events carry the peer address least-significant byte first.
    nonisolated static func id(for wireAddress: [UInt8]) -> String {
        "pt-" + SHA256.hash(data: Data(wireAddress)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    static func state(_ device: IOBluetoothDevice) -> DeviceState? {
        guard let address = device.addressString else { return nil }
        let parts = address.split { $0 == ":" || $0 == "-" }
        let bytes = parts.compactMap { UInt8($0, radix: 16) }
        guard parts.count == 6, bytes.count == 6, parts.allSatisfy({ $0.utf8.count == 2 }) else { return nil }
        let connected = device.isConnected()
        let mode = connected ? device.getEncryptionMode() : 255
        return DeviceState(id: id(for: bytes.reversed()), name: device.name == address ? nil : device.name,
                           paired: device.isPaired(), connected: connected, encrypted: mode <= 2 ? mode != 0 : nil)
    }

    static func known() -> [IOBluetoothDevice] {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let recent = IOBluetoothDevice.recentDevices(0) as? [IOBluetoothDevice] ?? []
        var seen = Set<String>()
        return (paired + recent.filter { $0.isConnected() }).filter {
            guard let key = $0.addressString else { return false }
            return seen.insert(key).inserted
        }
    }

    static func run(_ command: String, id: String?, seconds: Int?, output: Output) throws {
        let observer = MacDevices()
        let central = CBCentralManager(delegate: observer, queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: false])
        defer { central.delegate = nil }
        try wait(seconds: 20, message: "Waiting for Bluetooth permission timed out. Check System Settings and retry.") {
            observer.radio != .unknown && observer.radio != .resetting
        }
        try observer.checkRadio(allowOff: command == "paired")
        let inventory = known().compactMap { device in state(device).map { (device, $0) } }
        guard let id else {
            let rows = inventory.map(\.1).filter { command == "paired" ? $0.paired : $0.connected }
                .sorted { $0.id < $1.id }
            let table = rows.isEmpty ? "No \(command) devices reported by macOS." :
                (["ID\tPAIRED\tCONNECTED\tENCRYPTION\tNAME"] + rows.map(row)).joined(separator: "\n")
            try output.send(rows, table)
            return
        }
        let connecting = command == "connect"
        guard let index = DeviceState.target(id, in: inventory.map(\.1), connecting: connecting) else {
            throw CLIError(connecting ? "No unique saved pairing. Run pairtrail paired again." :
                            "No unique match. List paired or connected devices again.", 3)
        }
        let (device, initial) = inventory[index]
        if connecting {
            guard device.isPaired() else { throw CLIError("The pairing is no longer saved.", 3) }
            if !device.isConnected() {
                let status = device.openConnection(observer, withPageTimeout: BluetoothHCIPageTimeout(kDefaultPageTimeout.rawValue),
                                                   authenticationRequired: true)
                if status == kIOReturnSuccess {
                    try wait(seconds: 12, message: "Connection timed out. Check connected before retrying.") { observer.result != nil }
                }
                let code = observer.result ?? status
                guard code == kIOReturnSuccess else {
                    throw CLIError(String(format: "macOS could not connect (0x%08X). Check the accessory in Bluetooth settings.", code))
                }
            }
            guard let current = state(device), current.id == id, current.paired, current.connected else {
                throw CLIError("macOS did not confirm a connected link.")
            }
            try output.send(current, "Connected  " + row(current))
            return
        }

        try output.send(initial, "Watching  " + row(initial))
        var previous = initial
        var sequence = 0
        let end = seconds.map { ContinuousClock.now.advanced(by: .seconds($0)) }
        while true {
            let remaining = end.map { ContinuousClock.now.duration(to: $0) } ?? .seconds(1)
            if remaining <= .zero { return }
            let interval = min(1.0, Double(remaining.components.seconds) + Double(remaining.components.attoseconds) / 1e18)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: interval))
            try observer.checkRadio(allowOff: false)
            guard let current = state(device), current.id == id else { throw CLIError("The device identity changed.", 3) }
            for event in current.changes(from: previous, label: id, sequence: &sequence) {
                try output.event(event)
            }
            previous = current
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) { radio = central.state }

    @objc func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) { result = status }

    private func checkRadio(allowOff: Bool) throws {
        switch radio {
        case .poweredOn: return
        case .poweredOff where allowOff: return
        case .unauthorized: throw CLIError("Bluetooth access denied. Check System Settings → Privacy & Security → Bluetooth.")
        default: throw CLIError("Bluetooth is off or unavailable on this Mac.")
        }
    }

    private static func wait(seconds: Int, message: String, until ready: () -> Bool) throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !ready() {
            guard ContinuousClock.now < deadline else { throw CLIError(message) }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    private static func row(_ state: DeviceState) -> String {
        let encryption = state.encrypted.map { $0 ? "on" : "off" } ?? "unknown"
        return "\(state.id)\t\(state.paired)\t\(state.connected)\t\(encryption)\t\(state.name)"
    }
}
