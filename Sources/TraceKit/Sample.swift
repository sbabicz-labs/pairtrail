import Foundation

extension PacketLogger {
    // Fabricated records use the same decoder as a file, including direction and timestamps.
    package static var sample: Data {
        let packets: [(Int, [UInt8])] = [
            (0, [1, 0x3e, 19, 1, 0, 64, 0, 0, 0, 1, 2, 3, 4, 5, 6, 24, 0, 0, 0, 200, 0, 0]),
            (180, [3, 64, 32, 9, 0, 5, 0, 4, 0, 1, 10, 1, 0, 5]),
            (260, [2, 64, 0, 11, 0, 7, 0, 6, 0, 1, 1, 0, 9, 16, 3, 3]),
            (350, [3, 64, 32, 11, 0, 7, 0, 6, 0, 2, 3, 0, 9, 16, 3, 3]),
            (915, [1, 0x59, 5, 0, 64, 0, 1, 16]),
            (2180, [1, 3, 11, 0, 65, 0, 7, 8, 9, 10, 11, 12, 1, 0]),
            (2480, [0, 0x11, 4, 2, 65, 0]),
            (2970, [1, 6, 3, 5, 65, 0]),
            (3020, [1, 5, 4, 0, 65, 0, 19]),
        ]
        var result = Data()
        for (ms, packet) in packets {
            for value in [packet.count + 8, 1_800_000_000 + ms / 1000, (ms % 1000) * 1000] {
                withUnsafeBytes(of: UInt32(value).bigEndian) { result.append(contentsOf: $0) }
            }
            result.append(contentsOf: packet)
        }
        return result
    }
}
