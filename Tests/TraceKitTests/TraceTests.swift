import Foundation
import Testing
@testable import TraceKit

private func record(_ packet: [UInt8], at second: Int = 0, little: Bool = false) -> Data {
    var bytes = Data()
    for field in [packet.count + 8, second, 123456] {
        var value = little ? UInt32(field).littleEndian : UInt32(field).bigEndian
        withUnsafeBytes(of: &value) { bytes.append(contentsOf: $0) }
    }
    bytes.append(contentsOf: packet)
    return bytes
}

private func smp(_ opcode: UInt8, _ auth: UInt8, handle: UInt8 = 1, oob: UInt8 = 0, io: UInt8 = 1,
                 at second: Int = 0, direction: UInt8? = nil) -> Data {
    record([direction ?? (opcode == 1 ? 2 : 3), handle, 32, 11, 0, 7, 0, 6, 0,
            opcode, io, oob, auth, 16, 3, 3], at: second)
}

@Test func sampleStreamsOneByteAtATime() throws {
    var stream = PacketLogger()
    var events: [Event] = []
    for byte in PacketLogger.sample {
        events += try stream.read(Data([byte]))
    }
    try stream.finish()
    #expect(stream.count == 9 && stream.malformed == 0)
    #expect(events.map(\.id) == Array(1...9))
    #expect(events.filter { $0.level != .info }.map(\.title) == ["No identity check requested", "Authentication failed"])
    #expect(events[1].title == "Access denied")
    #expect(events[4].title == "Encryption enabled")
    #expect(events[4].device != events[5].device)
    #expect(abs(events[8].time.timeIntervalSince(events[0].time) - 3.02) < 0.00001)
}

@Test func packetInspectorExplainsTheExactRecord() throws {
    var stream = PacketLogger(includePackets: true)
    var rows: [Event] = []
    for byte in PacketLogger.sample { rows += try stream.read(Data([byte])) }
    try stream.finish()
    #expect(rows.count == 9 && rows.allSatisfy { $0.type == "event" && $0.packet != nil })
    let response = try #require(rows.first { $0.id == 4 }?.packet)
    #expect(response.name == "Pairing Response" && response.direction == "Received")
    #expect(response.headerHex == "40 20 0B 00 07 00 06 00" && response.length == 15)
    #expect(response.handle == "0x0040" && response.fields["Channel"] == "0x0006")
    #expect(response.fields["AuthReq"] == "0x09" && response.fields["MITM requested"] == "No")
    #expect(response.fields["Secure Connections"] == "Yes" && response.fields["Max key size"] == "16 B")
    #expect(rows[0].packet?.fields["Subevent"] == "0x01")
    #expect(rows[0].packet?.fields["Interval"] == "30.0 ms" && rows[0].packet?.fields["Timeout"] == "2000 ms")
    #expect(rows[1].packet?.fields["Error"] == "0x05" && rows[1].packet?.fields["Attribute"] == "0x0001")
    #expect(rows[4].packet?.fields["Encryption"] == "On" && rows[4].packet?.fields["Key size"] == "16 B")
    #expect(rows[6].packet?.direction == "Sent" && rows[6].packet?.fields["Opcode"] == "0x0411")
    #expect(rows[7].packet?.fields["Status"] == "0x05" && rows[8].packet?.fields["Reason"] == "0x13")
}

@Test func packetModeKeepsKeysAddressesAndApplicationValuesOutOfOutput() throws {
    let secret = Array("PRIVATE_KEY_DATA".utf8)
    let address: [UInt8] = [1, 2, 3, 4, 5, 6]
    let start = record([1, 3, 11, 0, 9, 0] + address + [1, 0])
    let key = record([1, 0x18, 23] + address + secret + [4])
    let enable = record([0, 0x19, 0x20, 28, 9, 0] + Array(repeating: 0xab, count: 10) + secret)
    let notify = record([3, 9, 32, 23, 0, 19, 0, 4, 0, 0x1b, 42, 0] + secret)
    let continuation = record([3, 9, 16, 16, 0] + secret)
    let other = record([2, 9, 0, 20, 0, 16, 0, 64, 0] + secret)
    let traffic = start + key + enable + notify + continuation + other
    var stream = PacketLogger(includePackets: true)
    let rows = try stream.read(traffic)
    try stream.finish()
    #expect(rows.count == 6 && stream.malformed == 0)
    #expect(rows.compactMap(\.packet?.headerHex) == [
        "03 0B", "18 17", "19 20 1C", "09 20 17 00 13 00 04 00", "09 10 10 00", "09 00 14 00 10 00 40 00"
    ])
    #expect(rows[1].packet?.fields["Key type"] == "0x04")
    #expect(rows[3].type == "packet" && rows[3].packet?.name == "Notification")
    #expect(rows[3].packet?.fields["Attribute"] == "0x002A" && rows[3].device == rows[0].device)
    #expect(rows[3].packet?.fields["Value size"] == "16 B")
    #expect(rows[4].packet?.fields["Channel"] == nil)
    let json = try #require(String(data: JSONEncoder().encode(rows), encoding: .utf8))
    for value in ["PRIVATE_KEY_DATA", "50 52 49 56", "AB AB AB AB", "01 02 03 04", "01:02:03:04"] {
        #expect(!json.contains(value))
    }
    var analysis = PacketLogger()
    let events = try analysis.read(traffic)
    #expect(events.count == 3 && events.allSatisfy { $0.packet == nil })
}

@Test func ordinaryTrafficHonorsDeviceBoundaries() throws {
    let opening = PacketLogger.sample.prefix(34)
    let notification = record([3, 64, 32, 7, 0, 3, 0, 4, 0, 27, 1, 0])
    let another = record([3, 65, 32, 7, 0, 3, 0, 4, 0, 27, 1, 0])
    let end = record([1, 5, 4, 0, 64, 0, 19])
    let reset = record([0, 3, 12, 0])
    var selected = PacketLogger(includePackets: true, matching: { $0 == [1, 2, 3, 4, 5, 6] })
    let rows = try selected.read(notification + opening + another + notification + end + notification)
    #expect(rows.map(\.id) == [2, 4, 5])
    #expect(try selected.read(opening + reset + notification).map(\.id) == [7])
    let reused = record([1, 3, 11, 0, 64, 0, 8, 7, 6, 5, 4, 3, 1, 0])
    #expect(try selected.read(opening + reused + notification).map(\.id) == [10])
    let damaged = record([1, 0x05, 4, 0])
    #expect(try selected.read(opening + damaged + notification).map(\.id) == [13])
    let truncatedReset = record([0, 3, 12, 1])
    #expect(try selected.read(opening + truncatedReset + notification).map(\.id) == [16])
    #expect(selected.malformed == 2)
    try selected.finish()
}

@Test func attributeDataShowsOperationAndSizeOnly() throws {
    var stream = PacketLogger(includePackets: true)
    for (opcode, name, body) in [(0x0a, "Read Request", [42, 0]), (0x0b, "Read Response", [170, 187]),
                                (0x12, "Write Request", [42, 0, 170, 187]), (0x13, "Write Response", []),
                                (0x52, "Write Command", [42, 0, 170, 187]), (0x1e, "Confirmation", [])] {
        let size = UInt8(body.count + 1)
        let packet: [UInt8] = [2, 1, 0, size + 4, 0, size, 0, 4, 0, UInt8(opcode)] + body.map { UInt8($0) }
        let detail = try #require(stream.read(record(packet)).first?.packet)
        #expect(detail.name == name && detail.direction == "Sent")
        #expect(detail.fields["Attribute"] == (body.first == 42 ? "0x002A" : nil))
        #expect(detail.fields["Value size"] == (body.last == 187 ? "2 B" : nil))
        #expect(!detail.headerHex.contains("AA BB"))
    }
    try stream.finish()
}

@Test func packetModeSkipsAdvertisementsAndHandlesShortRecords() throws {
    var reader = PacketLogger(includePackets: true)
    let unrelated = record([1, 0x3e, 2, 2, 0]) + record([0xfc, 72, 105])
    #expect(try reader.read(unrelated).isEmpty)
    for short: [UInt8] in [[1], [1, 0x3e, 0], [2], [2, 4, 32, 0, 0], [0, 0x11], [3, 1, 0, 4, 0, 0, 0, 6, 0]] {
        #expect(try reader.read(record(short)).isEmpty)
    }
    #expect(reader.malformed == 6)
    let fragment = record([3, 4, 32, 5, 0, 20, 0, 4, 0, 0x1b])
    let packet = try #require(reader.read(fragment).first?.packet)
    #expect(packet.name == "L2CAP fragment" && packet.fields["Attribute"] == nil)
    try reader.finish()
}

@Test func handlesBothHeaderOrdersAndRejectsBogusInput() throws {
    for little in [true, false] {
        var reader = PacketLogger()
        let events = try reader.read(record([1, 8, 4, 0, 42, 0, 0], at: 125, little: little))
        let event = try #require(events.first)
        #expect(event.title == "Encryption switched off")
        #expect(abs(event.time.timeIntervalSince1970 - 125.123456) < 0.00001)
        try reader.finish()
    }
    var reader = PacketLogger()
    #expect(throws: TraceError.self) { try reader.finish() }
    #expect(throws: TraceError.self) { try reader.read(Data(repeating: 255, count: 12)) }
    let firstLength = Int(PacketLogger.sample[3]) + 4
    for size in 1..<firstLength {
        var partial = PacketLogger()
        _ = try partial.read(PacketLogger.sample.prefix(size))
        #expect(throws: TraceError.self) { try partial.finish() }
    }
    var invalidTime = record([1, 6, 3, 0, 1, 0])
    invalidTime[8] = 1
    var parser = PacketLogger()
    #expect(throws: TraceError.self) { try parser.read(invalidTime) }
}

@Test func uncertainConnectionBoundariesClearTheSelectedDevice() throws {
    let opening = PacketLogger.sample.prefix(34)
    let encryption = record([1, 8, 4, 0, 64, 0, 0])
    let synchronous = record([1, 3, 11, 0, 64, 0, 8, 8, 8, 8, 8, 8, 0, 0])
    let resetCommand = record([0, 3, 12, 0])
    for boundary in [record([1]), record([1, 14, 3, 1, 3, 12]), synchronous, resetCommand] {
        var reader = PacketLogger(matching: { $0 == [1, 2, 3, 4, 5, 6] })
        let events = try reader.read(opening + boundary + encryption + opening)
        #expect(events.map(\.id) == [1, 4])
        #expect(reader.malformed == (boundary == synchronous || boundary == resetCommand ? 0 : 1))
    }
}

@Test func matchesOnlyFreshOppositeDirectionOffersOnTheSameLink() throws {
    let response = smp(2, 9)
    let disconnect = record([1, 5, 4, 0, 1, 0, 19])
    let reset = record([1, 14, 4, 1, 3, 12, 0])
    let failed = record([3, 1, 32, 6, 0, 2, 0, 6, 0, 5, 3])
    let newLink = record([1, 0x3e, 19, 1, 0, 1, 0] + Array(repeating: 0, count: 15))
    let request = smp(1, 9)
    var cases: [Data] = [response, smp(1, 9, handle: 2) + response]
    cases.append(request + smp(2, 9, at: 31))
    cases.append(request + smp(2, 9, direction: 2))
    for between in [disconnect, reset, failed, newLink, response] {
        cases.append(request + between + response)
    }
    for data in cases {
        var parser = PacketLogger()
        let final = try parser.read(data).last
        #expect(final?.title == "Pairing response")
        #expect(final?.level == .info)
    }
}

@Test func distinguishesIdentityProtectionFromEncryption() throws {
    for (exchange, expected) in [
        (smp(1, 9) + smp(2, 9), "No identity check requested"),
        (smp(1, 9) + smp(2, 13), "Pairing capabilities exchanged"),
        (smp(1, 13) + smp(2, 9), "Pairing capabilities exchanged"),
        (smp(1, 9, oob: 1) + smp(2, 9), "Pairing capabilities exchanged"),
        (smp(1, 5) + smp(2, 13), "Legacy pairing proposed")
    ] {
        var parser = PacketLogger()
        let events = try parser.read(exchange)
        #expect(events.last?.title == expected)
    }

    var noDisplay = PacketLogger()
    let offers = try noDisplay.read(smp(1, 13) + smp(2, 9, io: 3))
    #expect(offers.last?.title == "Identity check unavailable")
    let withOOB = try noDisplay.read(smp(1, 13, oob: 1) + smp(2, 9, io: 3))
    #expect(withOOB.last?.level == .info)

    var parser = PacketLogger()
    let events = try parser.read(record([1, 8, 4, 5, 1, 0, 0]) + record([1, 8, 4, 0, 1, 0, 1])
                                 + record([1, 0x30, 3, 5, 1, 0]) + record([1, 5, 4, 0, 1, 0, 0x3d]))
    #expect(events.map(\.title) == ["Encryption change failed", "Encryption enabled", "Key refresh failed", "Security check failed"])
    #expect(events.map(\.level) == [.failure, .info, .failure, .failure])
}

@Test func classicUsesOnlyMetadataFromTheCurrentConnection() throws {
    let key = Array("PRIVATE_KEY_DATA".utf8)
    let address: [UInt8] = [1, 2, 3, 4, 5, 6]
    let connection = record([1, 3, 11, 0, 9, 0] + address + [1, 0])
    let disconnected = record([1, 5, 4, 0, 9, 0, 19])
    for kind: UInt8 in [3, 4, 5, 7, 8] {
        let notification = record([1, 0x18, 23] + address + key + [kind])
        var reader = PacketLogger()
        let events = try reader.read(notification + connection + notification + disconnected + notification)
        #expect(events.count == 3)
        #expect(events[1].level == ([3, 4, 7].contains(kind) ? Level.review : Level.info))
        #expect(!String(describing: events).contains("PRIVATE_KEY_DATA"))
        #expect(!String(describing: events).contains("01:02:03"))
    }
}

@Test func ignoresSurroundingTrafficAndRejectsMalformedLengths() throws {
    var reader = PacketLogger()
    let unrelated = record([1, 0x3e, 2, 2, 0]) + record([0xfc, 72, 105]) + record([3, 1, 16, 2, 0, 5, 3])
    #expect(try reader.read(unrelated).isEmpty)
    #expect(reader.malformed == 0)
    for packet: [UInt8] in [[1], [1, 0x3e, 0], [1, 0x59, 4, 0, 0, 0, 1], [0, 17, 4, 1, 1],
                       [3, 1, 0, 1, 0, 0], [2, 1, 0, 5, 0, 1, 0, 6, 0, 1], [1, 6, 3, 0, 0, 255]] {
        #expect(try reader.read(record(packet)).isEmpty)
    }
    #expect(reader.malformed == 7)
    #expect(try reader.read(record([1, 6, 3, 0, 1, 0])).first?.title == "Authentication completed")
    try reader.finish()
}
