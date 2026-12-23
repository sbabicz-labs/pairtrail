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
