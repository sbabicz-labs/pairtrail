import AppKit
import TraceKit
import UniformTypeIdentifiers

@MainActor
final class Session: ObservableObject {
    enum Mode: String {
        case demo = "Demo", mac = "This Mac", trace = "Trace", stream = "Stream"
    }

    @Published private(set) var mode = Mode.demo
    @Published private(set) var events: [Event] = []
    @Published private(set) var records = 0
    @Published private(set) var malformed = 0
    @Published private(set) var running = false
    @Published private(set) var error: String?
    @Published var status = ""
    @Published var device: String? { didSet { selection = nil } }
    @Published var flaggedOnly = false { didSet { selection = nil } }
    @Published var selection: Int?
    private var reader: Task<Void, Never>?
    private var watcher: MacWatcher?
    private(set) var dropped = 0

    init() { demo() }

    var devices: [String] {
        var seen = Set<String>()
        var labels = events.compactMap { seen.insert($0.device).inserted ? $0.device : nil }
        if let device, !seen.contains(device) { labels.insert(device, at: 0) }
        return labels
    }

    var filtered: [Event] {
        events.filter { (device == nil || device == $0.device) && (!flaggedOnly || $0.level != .info) }
    }

    func demo() {
        reset(.demo)
        var trace = PacketLogger()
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
                var trace = PacketLogger()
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
        events.append(contentsOf: batch)
        if events.count > 2000 {
            dropped += events.count - 2000
            events.removeFirst(events.count - 2000)
        }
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
        records = 0
        malformed = 0
        dropped = 0
        error = nil
        device = nil
        selection = nil
        flaggedOnly = false
    }
}
