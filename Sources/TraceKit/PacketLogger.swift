import Foundation

package enum TraceError: LocalizedError {
    case invalid(Int), truncated(Int), empty, replaced, notRegular

    package var errorDescription: String? {
        switch self {
        case .invalid(let record): "Invalid PacketLogger header at record \(record). Select an Apple .pklg trace."
        case .truncated(let record): "Record \(record) is incomplete. Save the full trace or follow it as it grows."
        case .notRegular: "Choose a regular local file, or use standard input for a stream."
        case .empty: "This trace contains no PacketLogger records."
        case .replaced: "The trace was replaced or shortened. Reopen it to start a new session."
        }
    }
}

package struct PacketLogger {
    private var pending: [UInt8] = []
    private var littleEndian: Bool?
    private var analyzer: Analyzer
    package private(set) var count = 0
    package private(set) var malformed = 0

    package init(includePackets: Bool = false, matching: (@Sendable ([UInt8]) -> Bool)? = nil) {
        analyzer = Analyzer(matches: matching, includePackets: includePackets)
    }

    // Preserve partial records across reads, including splits inside the four-byte length.
    package mutating func read(_ chunk: Data) throws -> [Event] {
        var events: [Event] = []
        try read(chunk) { events.append($0) }
        return events
    }

    package mutating func read(_ chunk: Data, emit: (Event) throws -> Void) throws {
        pending.append(contentsOf: chunk)
        var offset = 0
        while pending.count - offset >= 12 {
            let header = pending[offset..<(offset + 12)]
            if littleEndian == nil { littleEndian = header[offset] != 0 || header[offset + 1] != 0 }
            let little = littleEndian == true
            func field(_ start: Int) -> Int {
                let index = offset + start
                let value = header[index..<(index + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                return Int(little ? value.byteSwapped : value)
            }
            let length = field(0)
            let micros = field(8)
            guard (9...65535).contains(length), micros < 1_000_000 else {
                throw TraceError.invalid(count + 1)
            }
            let end = offset + 4 + length
            guard pending.count >= end else { break }
            count += 1
            let date = Date(timeIntervalSince1970: Double(field(4)) + Double(micros) / 1_000_000)
            let kind = pending[offset + 12]
            if kind <= 3 {
                let packet = Array(pending[(offset + 13)..<end])
                let event: Event?
                do {
                    event = try analyzer.process(kind, packet, count, date)
                } catch {
                    malformed += 1
                    // A damaged connection boundary makes outstanding handle mappings uncertain.
                    if kind == 1 && (packet.isEmpty || [0x03, 0x05, 0x0e, 0x3e].contains(packet[0])) {
                        analyzer.reset()
                    }
                    event = nil
                }
                if let event { try emit(event) }
            } else if kind == 0xfe {
                analyzer.reset()
            }
            offset = end
        }
        if offset > 0 { pending.removeFirst(offset) }
    }

    package func finish() throws {
        guard pending.isEmpty else { throw TraceError.truncated(count + 1) }
        guard count > 0 else { throw TraceError.empty }
    }
}
