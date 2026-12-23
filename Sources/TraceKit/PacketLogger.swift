import Foundation

package enum TraceError: LocalizedError {
    case invalid(Int), truncated(Int), empty, replaced

    package var errorDescription: String? {
        switch self {
        case .invalid(let n): "Invalid PacketLogger header at record \(n). Select an Apple .pklg trace."
        case .truncated(let n): "Record \(n) is incomplete. Save the full trace or follow it as it grows."
        case .empty: "This trace contains no PacketLogger records."
        case .replaced: "The trace was replaced or shortened. Reopen it to start a new session."
        }
    }
}

package struct PacketLogger {
    private var pending: [UInt8] = []
    private var littleEndian: Bool?
    private var analyzer = Analyzer()
    package private(set) var count = 0
    package private(set) var malformed = 0

    package init() {}

    // Preserve partial records across reads, including splits inside the four-byte length.
    package mutating func read(_ chunk: Data) throws -> [Event] {
        pending.append(contentsOf: chunk)
        var offset = 0
        var events: [Event] = []
        while pending.count - offset >= 12 {
            let header = pending[offset..<(offset + 12)]
            if littleEndian == nil { littleEndian = header[offset] != 0 || header[offset + 1] != 0 }
            let little = littleEndian == true
            func field(_ start: Int) -> Int {
                let i = offset + start
                let value = header[i..<(i + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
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
                do {
                    let packet = Array(pending[(offset + 13)..<end])
                    if let event = try analyzer.process(kind, packet, count, date) { events.append(event) }
                } catch {
                    malformed += 1
                }
            } else if kind == 0xfe {
                analyzer.reset()
            }
            offset = end
        }
        if offset > 0 { pending.removeFirst(offset) }
        return events
    }

    package func finish() throws {
        guard pending.isEmpty else { throw TraceError.truncated(count + 1) }
        guard count > 0 else { throw TraceError.empty }
    }
}
