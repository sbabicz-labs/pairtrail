#if os(macOS)
import Foundation
import Testing
import TraceKit
@testable import Pairtrail

@MainActor @Test func aDeviceFilterNeverWidensWhenOlderEventsExpire() throws {
    let session = Session()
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
#endif
