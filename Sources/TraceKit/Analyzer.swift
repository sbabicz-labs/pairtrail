import Foundation

private enum PacketError: Error { case malformed }

private extension Array where Element == UInt8 {
    func word(_ i: Int) -> Int { Int(self[i]) | Int(self[i + 1]) << 8 }
}

private func hex(_ value: UInt8) -> String { String(format: "0x%02X", value) }

private struct Offer {
    let outbound: Bool
    let time: Date
    let auth: UInt8
    let io: UInt8
    let oob: Bool
}

private struct Link {
    let name: String
    var address: [UInt8]?
    var offer: Offer?
}

struct Analyzer {
    private var links: [Int: Link] = [:]
    private var serial = 0
    let matches: (@Sendable ([UInt8]) -> Bool)?

    init(matches: (@Sendable ([UInt8]) -> Bool)?) { self.matches = matches }

    mutating func reset() { links.removeAll() }

    private mutating func label(_ handle: Int, new transport: String? = nil, address: [UInt8]? = nil) -> String? {
        if transport == nil, let current = links[handle] { return current.name }
        if let matches {
            // A reused handle or an incomplete trace must never inherit the selected device.
            links[handle] = nil
            guard let address, matches(address) else { return nil }
        }
        serial += 1
        let name = String(format: "%@ %02d · %04X", transport ?? "Link", serial, handle)
        links[handle] = Link(name: name, address: transport == "Classic" ? address : nil)
        return name
    }

    mutating func process(_ kind: UInt8, _ p: [UInt8], _ number: Int, _ time: Date) throws -> Event? {
        switch kind {
        case 0:
            guard p.count >= 3, Int(p[2]) == p.count - 3 else { throw PacketError.malformed }
            let opcode = p.word(0)
            guard [0x0411, 0x0413, 0x2019].contains(opcode) else { return nil }
            let expected = opcode == 0x0411 ? 2 : (opcode == 0x0413 ? 3 : 28)
            guard p[2] == expected else { throw PacketError.malformed }
            let handle = p.word(3)
            guard handle <= 0x0eff else { throw PacketError.malformed }
            let title = opcode == 0x0411 ? "Authentication requested" : "Encryption change requested"
            guard let name = label(handle) else { return nil }
            return Event(number, time, name, "HCI ↑", title,
                         "The host issued a command. A later controller event reports its outcome.")
        case 1:
            guard p.count >= 2, p.count - 2 == p[1] else { throw PacketError.malformed }
            return try controller(p, number, time)
        case 2, 3:
            return try acl(p, kind == 2, number, time)
        default:
            return nil
        }
    }

    private mutating func controller(_ p: [UInt8], _ number: Int, _ time: Date) throws -> Event? {
        let source = "HCI ↓"
        if p[0] == 0x0e, p.count == 6, p.word(3) == 0x0c03, p[5] == 0 {
            reset()
            return nil
        }
        if p[0] == 0x18 {
            guard p.count == 25 else { throw PacketError.malformed }
            let address = Array(p[2..<8])
            guard let link = links.values.first(where: { $0.address == address }) else { return nil }
            // The type is the last byte. Never copy the link key into a finding.
            switch p[24] {
            case 0x03:
                return Event(number, time, link.name, source, "Debug key reported",
                             "The controller marked this Classic link key as a debug key.", .review,
                             "Turn off debug pairing on development hardware before normal use.")
            case 0x04, 0x07:
                return Event(number, time, link.name, source, "Unauthenticated pairing",
                             "The controller reported an unauthenticated Classic link key (Just Works). Encryption can still be active.", .review,
                             "Verify the accessory in person. Prefer numeric comparison or a passkey when available.")
            case 0x05, 0x08:
                return Event(number, time, link.name, source, "Authenticated pairing",
                             "The controller reported an authenticated Classic link key.")
            default:
                return nil
            }
        }

        let handle: Int
        if p[0] == 0x3e {
            guard p.count >= 3 else { throw PacketError.malformed }
            let lengths = [0x01: 19, 0x0a: 31, 0x29: 34]
            guard let length = lengths[Int(p[2])] else { return nil }
            guard p[1] == length else { throw PacketError.malformed }
            guard p[3] == 0 else { return nil }
            handle = p.word(4)
            guard handle <= 0x0eff else { throw PacketError.malformed }
            guard let name = label(handle, new: "LE", address: Array(p[8..<14])) else { return nil }
            return Event(number, time, name, source, "Low Energy connected",
                         "The controller opened a Bluetooth LE connection. Pairing and encryption are separate events.")
        }
        let lengths = [0x03: 11, 0x05: 4, 0x06: 3, 0x08: 4, 0x30: 3, 0x59: 5]
        guard let length = lengths[Int(p[0])] else { return nil }
        guard p[1] == length else { throw PacketError.malformed }
        if p[0] == 0x03 && (p[2] != 0 || p[11] != 1) { return nil }
        handle = p.word(3)
        guard handle <= 0x0eff else { throw PacketError.malformed }
        if p[0] == 0x03 {
            guard let name = label(handle, new: "Classic", address: Array(p[5..<11])) else { return nil }
            let state = p[12] == 0 ? "Encryption was off at connection time. It can start later." : "Encryption was already enabled."
            return Event(number, time, name, source, "Classic connected", state)
        }
        guard let name = label(handle) else { return nil }
        let status = p[2]
        let statusText = "The controller returned status \(hex(status))."
        let retry = "Check that you chose the intended device. If this repeats, review its pairing instructions and saved pairing."
        switch p[0] {
        case 0x05:
            guard status == 0 else { return nil }
            links[handle] = nil
            let reason = p[5]
            if reason == 0x05 || reason == 0x3d {
                return Event(number, time, name, source, "Security check failed",
                             "The controller closed the link after \(reason == 5 ? "authentication" : "a message integrity check") failed (\(hex(reason))).", .failure, retry)
            }
            return Event(number, time, name, source, "Disconnected", "The controller closed this connection. Reason \(hex(reason)).")
        case 0x06:
            if status != 0 {
                links[handle]?.offer = nil
                return Event(number, time, name, source, "Authentication failed", statusText, .failure, retry)
            }
            return Event(number, time, name, source, "Authentication completed",
                         "The controller reported success. This event alone does not identify the pairing method.")
        case 0x30:
            if status != 0 {
                return Event(number, time, name, source, "Key refresh failed", statusText, .failure, retry)
            }
            return Event(number, time, name, source, "Encryption key refreshed", "The controller completed the refresh.")
        default:
            links[handle]?.offer = nil
            guard status == 0 else {
                return Event(number, time, name, source, "Encryption change failed",
                             "\(statusText) The resulting state is unknown.", .failure, retry)
            }
            switch p[5] {
            case 0:
                return Event(number, time, name, source, "Encryption switched off",
                             "The controller reported that link encryption is off. This can be temporary.", .review,
                             "Check for a later encryption event before sending sensitive data.")
            case 1, 2:
                let size = p[0] == 0x59 && (1...16).contains(p[6]) ? " Reported key size \(p[6]) bytes." : ""
                return Event(number, time, name, source, "Encryption enabled",
                             "The controller confirmed link encryption.\(size) This does not establish how the peer was authenticated.")
            default:
                throw PacketError.malformed
            }
        }
    }

    private mutating func acl(_ p: [UInt8], _ outbound: Bool, _ number: Int, _ time: Date) throws -> Event? {
        guard p.count >= 4, p.word(2) == p.count - 4 else { throw PacketError.malformed }
        let header = p.word(0)
        let handle = header & 0x0fff
        guard header & 0xc000 == 0, header & 0x3000 != 0x1000 else { return nil }
        guard p.count >= 8, handle <= 0x0eff else { throw PacketError.malformed }
        let channel = p.word(6)
        guard channel == 6 || channel == 4 else { return nil }
        // shortcut: decode complete fixed-channel PDUs only, reassemble if long messages become relevant.
        guard p.word(4) <= p.count - 8 else { return nil }
        guard p.count >= 9, p.word(4) == p.count - 8 else { throw PacketError.malformed }
        let code = p[8]
        let arrow = outbound ? "↑" : "↓"
        if channel == 4 {
            guard code == 1 else { return nil }
            guard p.count == 13 else { throw PacketError.malformed }
            let errors = [5: "authentication", 8: "authorization", 12: "a larger encryption key", 15: "encryption"]
            guard let required = errors[Int(p[12])] else { return nil }
            guard let name = label(handle) else { return nil }
            return Event(number, time, name, "ATT \(arrow)", "Access denied",
                         "The \(outbound ? "Mac" : "peer") required \(required) for this operation. Rejecting access can be expected.")
        }
        guard [1, 2, 5].contains(code) else { return nil }
        guard let name = label(handle) else { return nil }
        let source = "SMP \(arrow)"
        let previous = links[handle]?.offer
        links[handle]?.offer = nil
        if code == 5 {
            guard p.count == 10 else { throw PacketError.malformed }
            return Event(number, time, name, source, "Pairing failed",
                         "The \(outbound ? "Mac" : "peer") ended pairing with reason \(hex(p[9])).", .failure,
                         "Confirm that both devices are ready to pair and that any displayed codes match.")
        }
        guard p.count == 15, p[9] <= 4, p[10] <= 1, (7...16).contains(p[12]) else {
            throw PacketError.malformed
        }
        let offer = Offer(outbound: outbound, time: time, auth: p[11], io: p[9], oob: p[10] == 1)
        if code == 1 {
            links[handle]?.offer = offer
            return Event(number, time, name, source, "Pairing requested",
                         "The \(outbound ? "Mac" : "peer") sent its pairing capabilities. Wait for the response to compare both sides.")
        }
        guard let request = previous, request.outbound != outbound,
              (0...30).contains(time.timeIntervalSince(request.time)) else {
            return Event(number, time, name, source, "Pairing response",
                         "No matching request in the last 30 seconds. Pairing protection is unknown.")
        }
        let legacy = request.auth & offer.auth & 0x08 == 0
        let noMITM = (request.auth | offer.auth) & 0x04 == 0 && !request.oob && !offer.oob
        let mode = legacy ? "At least one side did not offer LE Secure Connections." : "Both sides offered LE Secure Connections."
        if noMITM {
            return Event(number, time, name, source, "No identity check requested",
                         "Neither side requested man-in-the-middle protection or reported out-of-band data. \(mode)", .review,
                         "Verify the device in person. Prefer a passkey or numeric comparison if supported.")
        }
        if !request.oob && !offer.oob && (request.io == 3 || offer.io == 3) {
            return Event(number, time, name, source, "Identity check unavailable",
                         "A device reported no input or output, and neither side reported out-of-band data. The requested identity check cannot use a passkey or numeric comparison.", .review,
                         "Check whether pairing failed or continued without an identity check. Verify the accessory in person.")
        }
        if legacy {
            return Event(number, time, name, source, "Legacy pairing proposed", mode, .review,
                         "Check for accessory updates and prefer LE Secure Connections when available.")
        }
        return Event(number, time, name, source, "Pairing capabilities exchanged",
                     "\(mode) These requests do not prove which method completed.")
    }
}
