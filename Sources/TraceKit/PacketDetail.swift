import Foundation

// Only retain structural headers and explicitly decoded metadata. Never store the packet body.
package struct PacketDetail: Encodable, Sendable {
    package let kind: String
    package let direction: String
    package let length: Int
    package let headerHex: String
    package private(set) var handle: String?
    package private(set) var name: String
    package private(set) var fields: [String: String] = [:]

    var source: String {
        let layer = fields["Channel"] == "0x0004" ? "ATT" : (fields["Channel"] == "0x0006" ? "SMP" : kind)
        return "\(layer.hasPrefix("HCI") ? "HCI" : layer) \(direction == "Sent" ? "↑" : "↓")"
    }

    var description: String {
        "\(direction) \(length) bytes. Only the packet header and decoded fields are shown."
    }

    // Called after the analyzer checks the outer HCI lengths. A continuation has no L2CAP header.
    init?(_ type: UInt8, _ bytes: [UInt8]) {
        length = bytes.count
        direction = type == 0 || type == 2 ? "Sent" : "Received"
        let prefix: Int
        switch type {
        case 0:
            guard length >= 3 else { return nil }
            kind = "HCI command"
            prefix = 3
        case 1:
            guard length >= 2, Self.events[Int(bytes[0])] != nil else { return nil }
            if bytes[0] == 0x3e && (length < 3 || ![1, 10, 41].contains(bytes[2])) { return nil }
            kind = "HCI event"
            prefix = 2
        case 2, 3:
            guard length >= 4, bytes.word(0) & 0xc000 == 0, bytes.word(0) & 0xfff <= 0xeff else { return nil }
            kind = "ACL"
            prefix = bytes.word(0) & 0x3000 == 0x1000 ? 4 : 8
            guard length >= prefix else { return nil }
        default:
            return nil
        }
        headerHex = bytes.prefix(prefix).map { String(format: "%02X", $0) }.joined(separator: " ")
        name = kind
        switch type {
        case 0: command(bytes)
        case 1: event(bytes)
        default: acl(bytes)
        }
    }

    private static let events = [
        0x03: "Connection Complete", 0x05: "Disconnection Complete", 0x06: "Authentication Complete",
        0x08: "Encryption Change", 0x0e: "Command Complete", 0x0f: "Command Status",
        0x10: "Hardware Error", 0x13: "Completed Packets", 0x18: "Link Key Notification",
        0x30: "Encryption Key Refresh", 0x3e: "LE Connection Complete", 0x59: "Encryption Change v2"
    ]

    private mutating func command(_ data: [UInt8]) {
        let opcode = data.word(0)
        fields["Opcode"] = wordHex(opcode)
        switch opcode {
        case 0x0c03: name = "Reset"
        case 0x0411: name = "Authentication Requested"
        case 0x0413: name = "Set Connection Encryption"
        case 0x2019: name = "LE Enable Encryption"
        default: return
        }
        if length >= 5 { handle = wordHex(data.word(3)) }
        if opcode == 0x0413 && length == 6 { fields["Enable"] = byteHex(data[5]) }
    }

    private mutating func event(_ data: [UInt8]) {
        let code = Int(data[0])
        name = Self.events[code] ?? kind
        fields["Event"] = byteHex(data[0])
        switch code {
        case 0x0e where length >= 5:
            fields["Opcode"] = wordHex(data.word(3))
        case 0x0f where length == 6:
            fields["Status"] = byteHex(data[2])
            fields["Opcode"] = wordHex(data.word(4))
        case 0x18 where length == 25:
            fields["Key type"] = byteHex(data[24])
        case 0x3e where length >= 6:
            fields["Subevent"] = byteHex(data[2])
            fields["Status"] = byteHex(data[3])
            if data[2] != 1 { name = "LE Enhanced Connection Complete" }
            let interval = data[2] == 1 ? 14 : 26
            guard data[3] == 0, length >= interval + 6 else { return }
            handle = wordHex(data.word(4))
            if data[6] <= 1 { fields["Role"] = data[6] == 0 ? "Central" : "Peripheral" }
            fields["Interval"] = "\(Double(data.word(interval)) * 1.25) ms"
            fields["Latency"] = "\(data.word(interval + 2)) events"
            fields["Timeout"] = "\(data.word(interval + 4) * 10) ms"
        case 0x03, 0x05, 0x06, 0x08, 0x30, 0x59:
            guard length >= 5 else { return }
            fields["Status"] = byteHex(data[2])
            guard code != 3 || data[2] == 0 else { return }
            handle = wordHex(data.word(3))
            guard data[2] == 0 else { return }
            if code == 3 && length == 13 { fields["Encryption"] = byteHex(data[12]) }
            if code == 5 && length == 6 { fields["Reason"] = byteHex(data[5]) }
            if (code == 8 || code == 0x59) && length >= 6 {
                fields["Encryption"] = data[5] == 0 ? "Off" : "On"
                if length == 7 && data[5] != 0 && (1...16).contains(data[6]) {
                    fields["Key size"] = "\(data[6]) B"
                }
            }
        default: break
        }
    }

    private mutating func acl(_ data: [UInt8]) {
        let header = data.word(0)
        handle = wordHex(header & 0xfff)
        let boundary = (header >> 12) & 3
        fields["PB flag"] = String(boundary)
        guard boundary != 1 else { name = "ACL continuation"; return }
        let size = data.word(4)
        let channel = data.word(6)
        fields["Channel"] = wordHex(channel)
        fields["L2CAP"] = "\(size) B"
        guard size == length - 8 else { name = "L2CAP fragment"; return }
        name = "L2CAP data"
        guard size > 0, channel == 4 || channel == 6 else { return }
        fields["Opcode"] = byteHex(data[8])
        if channel == 4 {
            attribute(data)
        } else {
            pairing(data)
        }
    }

    private mutating func attribute(_ data: [UInt8]) {
        let opcode = data[8]
        switch opcode {
        case 0x01 where length == 13:
            name = "ATT Error Response"
            fields["Request"] = byteHex(data[9])
            fields["Attribute"] = wordHex(data.word(10))
            fields["Error"] = byteHex(data[12])
        case 0x0a, 0x12, 0x1b, 0x1d, 0x52:
            guard length >= 11 else { name = "ATT data"; return }
            fields["Attribute"] = wordHex(data.word(9))
            if opcode != 0x0a { fields["Value size"] = "\(length - 11) B" }
            let operations = [0x0a: "Read Request", 0x12: "Write Request", 0x1b: "Notification",
                              0x1d: "Indication", 0x52: "Write Command"]
            name = operations[Int(opcode)] ?? "ATT data"
        case 0x0b:
            name = "Read Response"
            fields["Value size"] = "\(length - 9) B"
        case 0x13: name = "Write Response"
        case 0x1e: name = "Confirmation"
        default: name = "ATT data"
        }
    }

    private mutating func pairing(_ data: [UInt8]) {
        name = "SMP data"
        switch data[8] {
        case 1, 2:
            let capabilities = ["Display", "Display + yes/no", "Keyboard", "None", "Keyboard + display"]
            guard length == 15, data[9] <= 4 else { return }
            name = data[8] == 1 ? "Pairing Request" : "Pairing Response"
            fields["I/O"] = capabilities[Int(data[9])]
            fields["Out of band"] = data[10] == 1 ? "Yes" : "No"
            fields["AuthReq"] = byteHex(data[11])
            fields["MITM requested"] = data[11] & 4 != 0 ? "Yes" : "No"
            fields["Secure Connections"] = data[11] & 8 != 0 ? "Yes" : "No"
            fields["Max key size"] = "\(data[12]) B"
        case 5 where length == 10:
            name = "Pairing Failed"
            fields["Reason"] = byteHex(data[9])
        default: break
        }
    }
}

private func byteHex(_ value: UInt8) -> String { String(format: "0x%02X", value) }
private func wordHex(_ value: Int) -> String { String(format: "0x%04X", value) }
