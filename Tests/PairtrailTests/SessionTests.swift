#if os(macOS)
import Foundation
import Testing
import TraceKit
@testable import Pairtrail

@MainActor @Test func updateNoticeShowsOnlyNewerVersionsAndSurvivesSourceChanges() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = Session(preferences: defaults)
    await session.checkForUpdates { "999.1.0" }
    #expect(session.availableVersion == "999.1.0" && session.updateStatus == nil)
    session.demoEnabled = true
    session.demoEnabled = false
    #expect(session.availableVersion == "999.1.0")
    await session.checkForUpdates { Release.current }
    #expect(session.availableVersion == nil && session.updateStatus == "No newer release found.")
    await session.checkForUpdates { "0.0.1" }
    #expect(session.availableVersion == nil)
    await session.checkForUpdates { throw URLError(.notConnectedToInternet) }
    #expect(!session.checkingForUpdates && session.updateStatus?.contains("Could not verify") == true)
    await session.checkForUpdates { "not-a-version" }
    #expect(session.availableVersion == nil && session.updateStatus?.contains("Could not verify") == true)
}

@MainActor @Test func aDeviceFilterNeverWidensWhenOlderEventsExpire() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = Session(preferences: defaults)
    session.demoEnabled = true
    session.filter = .events
    let selected = try #require(session.events.first?.device)
    session.device = selected
    session.append((10...2010).map { Event($0, Date(), "Other", "Mac", "Connected", "Test") })
    #expect(session.events.count == 2000)
    #expect(session.filtered.isEmpty)
    #expect(session.device == selected)
    #expect(session.devices.contains(selected))
    session.append([Event(2011, Date(), selected, "Mac", "Disconnected", "Test")])
    #expect(session.filtered.map(\.id) == [2011])
    session.demo()
    #expect(session.device == nil)
}

@MainActor @Test func demoIsOptInAndClearsWithoutTouchingTraces() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = Session(preferences: defaults)
    session.demo()
    #expect(session.mode == .idle && session.records == 0 && session.events.isEmpty)
    session.demoEnabled = true
    #expect(session.mode == .demo && session.records == 9 && session.packets.count == 9)
    #expect(Session(preferences: defaults).mode == .demo)
    session.device = session.devices.first
    session.demoEnabled = false
    #expect(session.mode == .idle && session.events.isEmpty && session.packets.isEmpty)
    #expect(session.selection == nil && session.device == nil && session.records == 0 && session.startTime == nil)
    #expect(Session(preferences: defaults).mode == .idle)

    let url = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    try PacketLogger.sample.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    session.open(url, follow: true)
    session.demoEnabled = true
    session.demoEnabled = false
    #expect(session.mode == .trace && session.running)
    session.stop()
}

@MainActor @Test func dataPacketsCannotEvictWarnings() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let session = Session(preferences: defaults)
    session.demoEnabled = true
    var reader = PacketLogger(includePackets: true)
    let notification = Data([0, 0, 0, 20, 0, 0, 0, 1, 0, 0, 0, 0, 3, 64, 32, 7, 0, 3, 0, 4, 0, 27, 1, 0])
    for _ in 0..<2001 { session.append(try reader.read(notification)) }
    #expect(session.packets.count == 2000 && session.droppedPackets == 10)
    #expect(session.events.count == 9 && session.dropped == 0)
    session.filter = .flagged
    #expect(session.filtered.map(\.id) == [4, 8])
    #expect(session.filtered.allSatisfy { $0.packet != nil })
}
#endif
