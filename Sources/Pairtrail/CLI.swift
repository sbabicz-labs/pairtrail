import Foundation
import TraceKit

struct CLIError: LocalizedError {
    let message: String
    let code: Int32
    init(_ message: String, _ code: Int32 = 1) {
        self.message = message
        self.code = code
    }
    var errorDescription: String? { message }
}

struct Output {
    let json: Bool

    func send(_ value: some Encodable, _ text: @autoclosure () -> String, to file: FileHandle = .standardOutput) throws {
        var data: Data
        if json {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            data = try encoder.encode(value)
        } else {
            data = Data(text().utf8)
        }
        data.append(10)
        // FileHandle can lose the underlying EPIPE on Linux.
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let start = buffer.baseAddress else { return }
            var sent = 0
            while sent < buffer.count {
                let count = write(file.fileDescriptor, start.advanced(by: sent), buffer.count - sent)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else {
                    throw POSIXError(count == 0 ? .EIO : POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                sent += count
            }
        }
    }

    func event(_ event: Event) throws {
        try send(event, describe(event))
    }

    private func describe(_ event: Event) -> String {
        let timestamp = event.time.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3)))
        let advice = event.advice.map { " \($0)" } ?? ""
        let line = "\(timestamp)  #\(event.id)  \(event.device)  \(event.source)  "
            + "[\(event.level.rawValue)] \(event.title) — \(event.detail)\(advice)"
        guard let packet = event.packet else { return line }
        let handle = packet.handle.map { " · Handle \($0)" } ?? ""
        let fields = packet.fields.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        return line + "\n    \(packet.kind) · \(packet.name) · \(packet.direction) · \(packet.length) B\(handle)"
            + "\n    Header \(packet.headerHex)  " + fields.joined(separator: " · ")
    }
}

@main
enum PairtrailMain {
    private static let help = """
    Pairtrail — Bluetooth connection diagnostics

      pairtrail paired                          List saved pairings
      pairtrail connected                       List connected devices
      pairtrail watch ID [--seconds N]          Follow one device without connecting
      pairtrail connect ID                      Request an authenticated link to a paired device
      pairtrail trace FILE|- [--device ID]       Read a .pklg file or binary standard input
      pairtrail demo [--packets]                 Analyze the built-in sample
      pairtrail --version                       Print the installed version
      pairtrail update --check                  Check for an official update
      pairtrail update [--sha256 HEX]           Verify and install the newest Mac release
      pairtrail --help                          Show this help

    Append --json for machine-readable output. Use the exact ID from paired or connected.
    Add --packets for HCI and ACL headers, decoded fields and ordinary data traffic without payloads.
    Use trace FILE --follow to keep reading a growing file until Control-C.
    Watch runs until Control-C unless N is 1–3600 seconds. Device commands require macOS.
    On Mac, no arguments open the app. --stdin sends a packet stream to the app window.
    """

    @MainActor static func main() async {
        var args = Array(CommandLine.arguments.dropFirst())
        #if os(macOS)
        if args.isEmpty || args == ["--stdin"] || args.first?.hasPrefix("-psn_") == true {
            PairtrailApp.main()
            return
        }
        #endif
        // A downstream reader such as head may intentionally stop after one event.
        signal(SIGPIPE, SIG_IGN)
        let output = Output(json: args.last == "--json")
        if output.json { args.removeLast() }
        do {
            if args.first == "update" {
                try await update(Array(args.dropFirst()), output: output)
                return
            }
            #if os(macOS)
            if !output.json, isatty(STDOUT_FILENO) != 0, isatty(STDERR_FILENO) != 0,
               let command = args.first, ["paired", "connected", "watch", "connect", "trace", "demo"].contains(command),
               let version = await Updates.notice() {
                try? output.send(["latest": version], "Pairtrail \(version) available. Run pairtrail update.", to: .standardError)
            }
            #endif
            try run(args, output: output)
        } catch let error as POSIXError where error.code == .EPIPE {
            return
        } catch {
            let code = (error as? CLIError)?.code ?? 1
            struct Failure: Encodable {
                let type = "error"
                let code: Int32
                let message: String
            }
            try? output.send(Failure(code: code, message: error.localizedDescription),
                             "pairtrail: \(error.localizedDescription)", to: .standardError)
            exit(code)
        }
    }

    private static func update(_ args: [String], output: Output) async throws {
        let pinned = args.count == 2 && args.first == "--sha256" && Release.validHash(args[1])
        guard args.isEmpty || args == ["--check"] || pinned else {
            throw CLIError("Usage: pairtrail update [--check | --sha256 HEX] [--json]", 64)
        }
        #if os(macOS)
        try await Updates.run(check: args == ["--check"], pin: pinned ? args[1] : nil, output: output)
        #else
        throw CLIError("App updates require macOS.")
        #endif
    }

    private static let usage = CLIError("Invalid arguments. Run pairtrail --help for usage.", 64)

    @MainActor private static func run(_ args: [String], output: Output) throws {
        guard let command = args.first else { throw usage }
        switch command {
        case "--version", "version":
            guard args.count == 1 else { throw usage }
            try output.send(["version": Release.current], Release.current)
        case "help", "--help", "-h":
            guard args.count == 1 else { throw usage }
            try output.send(["help": help], help)
        case "demo":
            guard args.count == 1 || args == ["demo", "--packets"] else { throw usage }
            try analyze(nil, matching: nil, packets: args.count == 2, output: output)
        case "trace":
            try trace(args.dropFirst(), output: output)
        case "paired", "connected", "watch", "connect":
            var seconds: Int?
            if command == "paired" || command == "connected" {
                guard args.count == 1 else { throw usage }
            } else {
                if command == "watch", args.count == 4, args[2] == "--seconds",
                   let value = Int(args[3]), (1...3600).contains(value) {
                    seconds = value
                } else if args.count != 2 { throw usage }
                _ = try checkedID(args[1])
            }
            #if os(macOS)
            try MacDevices.run(command, id: args.count > 1 ? args[1].lowercased() : nil,
                               seconds: seconds, output: output)
            #else
            throw CLIError("Device commands require macOS.")
            #endif
        default:
            throw usage
        }
    }

    private static func trace(_ args: ArraySlice<String>, output: Output) throws {
        var options = args
        guard let file = options.popFirst(), !file.isEmpty, file == "-" || !file.hasPrefix("-") else { throw usage }
        var packets = false
        var follow = false
        var filter: (@Sendable ([UInt8]) -> Bool)?
        while let option = options.popFirst() {
            switch option {
            case "--packets" where !packets: packets = true
            case "--follow" where !follow && file != "-": follow = true
            case "--device" where filter == nil:
                guard let value = options.popFirst() else { throw usage }
                let id = try checkedID(value)
                #if os(macOS)
                filter = { MacDevices.id(for: $0) == id }
                #else
                throw CLIError("Device filtering requires macOS.")
                #endif
            default: throw usage
            }
        }
        let input = file == "-" ? TraceInput(.standardInput) : try TraceInput(URL(fileURLWithPath: file), follow: follow)
        try analyze(input, matching: filter, packets: packets, output: output)
    }

    private static func checkedID(_ value: String) throws -> String {
        guard DeviceState.validID(value) else {
            throw CLIError("Use an exact device ID from pairtrail paired or pairtrail connected.", 64)
        }
        return value.lowercased()
    }

    private static func analyze(_ input: TraceInput?, matching: (@Sendable ([UInt8]) -> Bool)?,
                                packets: Bool, output: Output) throws {
        struct Summary: Encodable {
            let type = "summary"
            var records = 0
            var events = 0
            var flagged = 0
            var malformed = 0
            var packets: Int?
        }
        var trace = PacketLogger(includePackets: packets, matching: matching)
        var summary = Summary(packets: packets ? 0 : nil)
        func consume(_ bytes: Data) throws {
            try trace.read(bytes) { event in
                try output.event(event)
                if event.type == "event" { summary.events += 1 }
                if event.packet != nil { summary.packets? += 1 }
                if event.level != .info { summary.flagged += 1 }
            }
        }
        if let input {
            while let bytes = try input.next() {
                if bytes.isEmpty {
                    Thread.sleep(forTimeInterval: 0.15)
                } else { try consume(bytes) }
            }
        } else {
            try consume(PacketLogger.sample)
        }
        try trace.finish()
        summary.records = trace.count
        summary.malformed = trace.malformed
        let total = summary.packets.map { "\($0) packets, " } ?? ""
        try output.send(summary, "\(summary.records) records, \(total)\(summary.events) events, "
                        + "\(summary.flagged) flagged, \(summary.malformed) malformed")
        if matching != nil && summary.events == 0 {
            throw CLIError("No matching connection record. Start the trace before connecting. Some LE addresses rotate.", 3)
        }
    }
}
