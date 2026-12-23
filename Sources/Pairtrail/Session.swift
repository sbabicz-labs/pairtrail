import AppKit
import TraceKit
import UniformTypeIdentifiers

@MainActor
final class Session: ObservableObject {
    enum Mode: String {
        case idle = "Ready", demo = "Demo", mac = "This Mac", trace = "Trace", stream = "Stream"
    }
    enum Filter { case packets, events, flagged }

    @Published private(set) var mode = Mode.idle
    @Published private(set) var events: [Event] = []
    @Published private(set) var packets: [Event] = []
    @Published private(set) var records = 0
    @Published private(set) var malformed = 0
    @Published private(set) var running = false
    @Published private(set) var error: String?
    @Published var availableVersion: String? {
        didSet { if availableVersion != nil { updateStatus = nil } }
    }
    @Published private(set) var checkingForUpdates = false
    @Published private(set) var updateStatus: String?
    @Published var status = "Choose a source to start"
    @Published var device: String? { didSet { selection = nil } }
    @Published var filter = Filter.events { didSet { selection = nil } }
    @Published var selection: Int?
    @Published var demoEnabled: Bool {
        didSet {
            preferences.set(demoEnabled, forKey: "showDemoData")
            if demoEnabled && mode == .idle { demo() }
            if !demoEnabled && mode == .demo {
                reset(.idle)
                status = "Choose a source to start"
            }
        }
    }
    private let preferences: UserDefaults
    private var reader: Task<Void, Never>?
    private var watcher: MacWatcher?
    private(set) var dropped = 0
    private(set) var droppedPackets = 0
    private(set) var startTime: Date?

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        demoEnabled = preferences.bool(forKey: "showDemoData")
        if demoEnabled { demo() }
    }

    var hasPacketSource: Bool { mode == .demo || mode == .stream || mode == .trace }
    var visibleSource: [Event] { filter == .packets ? packets : events }

    func checkForUpdates(fetch: () async throws -> String = { try await Updates.latest().version }) async {
        guard !checkingForUpdates else { return }
        checkingForUpdates = true
        defer { checkingForUpdates = false }
        do {
            let version = try await fetch()
            guard Release.validVersion(version) else { throw CLIError("Invalid release version.") }
            availableVersion = Release.newer(version) ? version : nil
            updateStatus = availableVersion == nil ? "No newer release found." : nil
        } catch {
            updateStatus = "Could not verify the latest release. Try again later."
        }
    }

    var devices: [String] {
        var seen = Set<String>()
        var labels = visibleSource.compactMap { seen.insert($0.device).inserted ? $0.device : nil }
        if let device, !seen.contains(device) { labels.insert(device, at: 0) }
        return labels
    }

    var filtered: [Event] {
        visibleSource.filter { (device == nil || device == $0.device) && (filter != .flagged || $0.level != .info) }
    }

    func demo() {
        guard demoEnabled else { return }
        reset(.demo)
        var trace = PacketLogger(includePackets: true)
        do {
            append(try trace.read(PacketLogger.sample))
            try trace.finish()
            records = trace.count
            selection = events.first { $0.level == .review }?.id
            status = "Synthetic trace · No Bluetooth access"
        } catch { fail(error.localizedDescription) }
    }

    func watch() {
        reset(.mac)
        running = true
        status = "Waiting for Bluetooth access"
        watcher = MacWatcher()
        watcher?.start(self)
    }

    func chooseFile() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [UTType(filenameExtension: "pklg") ?? .data]
        dialog.title = "Open an Apple PacketLogger trace"
        let follow = NSButton(checkboxWithTitle: "Follow new records as the file grows", target: nil, action: nil)
        follow.sizeToFit()
        dialog.accessoryView = follow
        dialog.isAccessoryViewDisclosed = true
        if dialog.runModal() == .OK, let url = dialog.url {
            open(url, follow: follow.state == .on)
        }
    }

    func open(_ url: URL?, follow: Bool = false) {
        reset(url == nil ? .stream : .trace)
        running = true
        status = url == nil ? "Reading standard input" : (follow ? "Following a growing trace" : "Reading trace")
        reader = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let input = try url.map { try TraceInput($0, follow: follow) } ?? TraceInput(.standardInput)
                var trace = PacketLogger(includePackets: true)
                while !Task.isCancelled {
                    guard let data = try input.next() else {
                        try trace.finish()
                        await self?.complete()
                        return
                    }
                    if data.isEmpty {
                        try await Task.sleep(for: .milliseconds(150))
                        continue
                    }
                    var events: [Event] = []
                    do {
                        try trace.read(data) { events.append($0) }
                    } catch {
                        await self?.receive(events, count: trace.count, malformed: trace.malformed)
                        throw error
                    }
                    await self?.receive(events, count: trace.count, malformed: trace.malformed)
                }
            } catch {
                if !Task.isCancelled { await self?.fail(error.localizedDescription) }
            }
        }
    }

    private func receive(_ batch: [Event], count: Int, malformed: Int) {
        guard !Task.isCancelled else { return }
        records = count
        self.malformed = malformed
        append(batch)
    }

    func append(_ batch: [Event]) {
        guard !batch.isEmpty else { return }
        if startTime == nil { startTime = batch.first?.time }
        // Bulk data packets must not evict the connection or its findings from the event timeline.
        let data = batch.filter { $0.packet != nil }
        let analysis = batch.filter { $0.type == "event" }
        if !data.isEmpty { droppedPackets += Self.retain(data, in: &packets) }
        if !analysis.isEmpty { dropped += Self.retain(analysis, in: &events) }
    }

    private static func retain(_ batch: [Event], in history: inout [Event]) -> Int {
        let excess = max(0, history.count + batch.count - 2000)
        if excess > 0 { history.removeFirst(min(excess, history.count)) }
        history.append(contentsOf: batch.suffix(2000))
        return excess
    }

    private func complete() {
        guard !Task.isCancelled else { return }
        running = false
        status = "Trace complete"
    }

    func fail(_ message: String) {
        guard !Task.isCancelled else { return }
        stop()
        status = "Stopped"
        error = message
    }

    func stop() {
        reader?.cancel()
        reader = nil
        watcher?.stop()
        watcher = nil
        if running { status = "Stopped" }
        running = false
    }

    private func reset(_ mode: Mode) {
        stop()
        self.mode = mode
        events = []
        packets = []
        startTime = nil
        records = 0
        malformed = 0
        dropped = 0
        droppedPackets = 0
        error = nil
        device = nil
        selection = nil
        filter = hasPacketSource ? .packets : .events
    }
}
