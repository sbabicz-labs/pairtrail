import Foundation

package struct DeviceState: Encodable, Equatable {
    package let type = "device"
    package let id: String
    package let name: String
    package let paired: Bool
    package let connected: Bool
    package let encrypted: Bool?

    package init(id: String, name: String?, paired: Bool, connected: Bool, encrypted: Bool?) {
        self.id = id
        // Device names are untrusted terminal output, including control and direction overrides.
        let scalars = (name ?? "").unicodeScalars.prefix(80).filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
        }
        let cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
        self.name = cleaned.isEmpty ? "Unnamed device" : cleaned
        self.paired = paired
        self.connected = connected
        self.encrypted = connected ? encrypted : nil
    }

    package static func validID(_ id: String) -> Bool {
        id.hasPrefix("pt-") && id.utf8.count == 15 && id.dropFirst(3).allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    package static func target(_ id: String, in devices: [DeviceState], connecting: Bool) -> Int? {
        let matches = devices.indices.filter { devices[$0].id == id }
        guard validID(id), matches.count == 1, let index = matches.first else { return nil }
        let candidate = devices[index]
        guard candidate.paired || (!connecting && candidate.connected) else { return nil }
        return index
    }

    package func changes(from previous: DeviceState?, label: String, sequence: inout Int) -> [Event] {
        var events: [Event] = []
        func emit(_ title: String, _ detail: String, _ level: Level = .info, _ advice: String? = nil) {
            sequence += 1
            events.append(Event(sequence, Date(), label, "Mac", title, detail, level, advice))
        }
        if !connected {
            if previous?.connected == true { emit("Disconnected", "macOS no longer reports this connection.") }
        } else if let previous, previous.connected, previous.id == id {
            if paired != previous.paired {
                emit(paired ? "Pairing saved" : "Pairing no longer listed",
                     "macOS changed the saved pairing state. It does not reveal the pairing method.")
            }
            if encrypted != previous.encrypted, let encrypted {
                let review = previous.encrypted == true && !encrypted
                emit(encrypted ? "Encryption reported on" : "Encryption reported off",
                     "The macOS baseband encryption reading changed. Confirm the timing with a controller trace.",
                     review ? .review : .info, review ? "Check for a later return to encryption before sharing sensitive data." : nil)
            }
        } else {
            let state = encrypted == true ? "on" : (encrypted == false ? "off" : "unknown")
            emit(paired ? "Connected · pairing saved" : "Connected · no saved pairing",
                 "macOS reports baseband encryption \(state). This first sample can precede authentication. Use a trace for pairing details.")
        }
        return events
    }
}
