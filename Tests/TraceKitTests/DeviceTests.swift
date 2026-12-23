import Foundation
import Testing
@testable import TraceKit

private func device(_ encrypted: Bool?, paired: Bool = true, up: Bool = true, name: String? = nil) -> DeviceState {
    DeviceState(id: "pt-7192385c3c06", name: name, paired: paired, connected: up, encrypted: encrypted)
}

@Test func deviceNamesAreSingleLineTerminalData() throws {
    let state = device(false, name: " \u{1b}[31mSpeaker\n\t\u{202e}\u{2066} \u{2028}A ")
    #expect(state.name == "[31mSpeaker A")
    #expect(device(nil, name: String(repeating: "x", count: 1000)).name.count == 80)
    #expect(device(false, up: false).encrypted == nil)
    #expect(DeviceState.validID(state.id))
    for value in ["", "Speaker", "pt-1", "pt-7192385c3c06\n", "pt-zzzzzzzzzzzz", "01:02:03:04:05:06"] {
        #expect(!DeviceState.validID(value))
    }
    let result = try JSONEncoder().encode(state)
    let decoded = try #require(JSONSerialization.jsonObject(with: result) as? [String: Any])
    #expect(decoded["name"] as? String == state.name)
}

@Test func targetMustBeUniqueAndConnectionRequiresAPairing() {
    let saved = device(nil, up: false, name: "Desk Speaker")
    let live = device(true, paired: false, name: "Desk Speaker")
    let other = DeviceState(id: "pt-111111111111", name: "Desk Speaker", paired: true, connected: true, encrypted: true)
    #expect(DeviceState.target(saved.id, in: [other, saved], connecting: true) == 1)
    #expect(DeviceState.target(saved.id, in: [saved, saved], connecting: true) == nil)
    #expect(DeviceState.target(saved.id, in: [other], connecting: false) == nil)
    #expect(DeviceState.target("Desk Speaker", in: [saved], connecting: true) == nil)
    #expect(DeviceState.target(live.id, in: [live], connecting: true) == nil)
    #expect(DeviceState.target(live.id, in: [live], connecting: false) == 0)
}

@Test func onlyAnObservedLossOfEncryptionRaisesAReview() {
    var sequence = 0
    var prior: DeviceState?
    var events: [Event] = []
    for current in [device(false), device(true), device(true), device(false), device(nil), device(false),
                    device(true, up: false), device(false, up: false), device(false, paired: false), device(false)] {
        events += current.changes(from: prior, label: "Test", sequence: &sequence)
        prior = current
    }
    #expect(events.map(\.id) == Array(1...7))
    #expect(events.filter { $0.level != .info }.map(\.id) == [3])
    #expect(events.filter { $0.title == "Disconnected" }.count == 1)
    #expect(events.last?.title == "Pairing saved")
}

@Test func filterRequiresAPositiveMatchAndExpiresWithTheConnection() throws {
    var le = PacketLogger(matching: { $0 == [1, 2, 3, 4, 5, 6] })
    let events = try le.read(PacketLogger.sample)
    #expect(events.map(\.id) == [1, 2, 3, 4, 5])
    #expect(le.count == 9)
    var classic = PacketLogger(matching: { $0 == [7, 8, 9, 10, 11, 12] })
    #expect(try classic.read(PacketLogger.sample).map(\.id) == [6, 7, 8, 9])

    let encryption = Data([0, 0, 0, 15, 0, 0, 0, 0, 0, 0, 0, 0, 1, 8, 4, 0, 64, 0, 0])
    let disconnect = Data([0, 0, 0, 15, 0, 0, 0, 0, 0, 0, 0, 0, 1, 5, 4, 0, 64, 0, 19])
    #expect(try le.read(disconnect + encryption).map(\.title) == ["Disconnected"])
    var reused = PacketLogger(matching: { $0 == [1, 2, 3, 4, 5, 6] })
    let opening = PacketLogger.sample.prefix(34)
    var other = opening
    other[21] = 22
    #expect(try reused.read(encryption + opening + other + encryption).map(\.id) == [2])
    var damaged = PacketLogger(matching: { _ in true })
    let bad = Data([0, 0, 0, 11, 0, 0, 0, 0, 0, 0, 0, 0, 1, 5, 0])
    #expect(try damaged.read(opening + bad + encryption).map(\.id) == [1])
    #expect(damaged.malformed == 1)
}

@Test func preservesValidEventsBeforeAnInvalidHeader() {
    var reader = PacketLogger()
    var events: [Event] = []
    #expect(throws: TraceError.self) {
        try reader.read(PacketLogger.sample + Data(repeating: 0, count: 12)) { events.append($0) }
    }
    #expect(events.count == 9)
    #expect(reader.count == 9)
}
