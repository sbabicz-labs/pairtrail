import SwiftUI
import TraceKit

private let ocean = Color(red: 0.17, green: 0.37, blue: 0.91)
private let mint = Color(red: 0.39, green: 0.94, blue: 0.82)

private extension Level {
    func color(_ scheme: ColorScheme) -> Color {
        switch self {
        case .info: .secondary
        case .review: scheme == .dark ? .orange : Color(red: 0.66, green: 0.32, blue: 0.01)
        case .failure: scheme == .dark ? .red : Color(red: 0.76, green: 0.10, blue: 0.15)
        }
    }

    var icon: String {
        switch self {
        case .info: "info.circle"
        case .review: "exclamationmark.triangle.fill"
        case .failure: "xmark.octagon.fill"
        }
    }
}

struct Dashboard: View {
    @ObservedObject var session: Session
    @AppStorage("automaticUpdateChecks") private var automaticChecks = true
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? .cyan : ocean }

    var body: some View {
        let rows = session.filtered
        let selection = rows.first { $0.id == session.selection } ?? rows.last
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                header
                if let error = session.error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14).background(Color.red.opacity(0.1))
                }
                if session.mode == .idle {
                    start
                } else if rows.isEmpty {
                    emptyState
                } else {
                    timeline(rows, selection?.id)
                    if let selection { inspector(selection) }
                }
                if session.mode != .idle { footer }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .tint(accent)
        .task(id: automaticChecks && phase == .active) {
            if !automaticChecks { session.availableVersion = nil }
            if automaticChecks && phase == .active {
                let version = await Updates.notice()
                if !Task.isCancelled { session.availableVersion = version }
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(mint)
                Text("Pairtrail").font(.system(size: 23, weight: .bold, design: .rounded))
                Text(Release.current).font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75)).accessibilityLabel("Version \(Release.current)")
            }
            .padding(.leading, 10).padding(.bottom, 26)

            section("Source")
            sourceButton("Watch Mac", "antenna.radiowaves.left.and.right", session.mode == .mac, session.watch)
            sourceButton("Open Trace…", "folder", session.mode == .trace, session.chooseFile)
            if session.demoEnabled {
                sourceButton("Show Demo", "play.circle", session.mode == .demo, session.demo)
            }
            Divider().overlay(.white.opacity(0.08)).padding(.vertical, 19)
            section("Connections")
            ScrollView {
                LazyVStack(spacing: 4) {
                    if session.mode == .idle {
                        Text("No source selected").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 11)
                    } else {
                        deviceButton(nil)
                        ForEach(session.devices, id: \.self) { deviceButton($0) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                if let available = session.availableVersion,
                   let url = URL(string: "\(Release.repository)/releases/tag/v\(available)") {
                    Link("New version \(available) ↗", destination: url)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(mint)
                        .help("Run pairtrail update in Terminal.")
                        .padding(.bottom, 8)
                }
                SettingsLink {
                    Label("Settings…", systemImage: "gearshape")
                        .font(.system(size: 14, weight: .medium)).padding(.vertical, 8)
                }.buttonStyle(.plain).help("Control demo data and update checks")
                Label("Local analysis", systemImage: "lock")
                    .font(.system(size: 13, weight: .semibold))
                Text("No uploads or saved history.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.68))
            }
            .padding(.leading, 10)
        }
        .padding(.horizontal, 15).padding(.top, 43).padding(.bottom, 24)
        .frame(width: 214)
        .background(Color(red: 0.065, green: 0.105, blue: 0.205).ignoresSafeArea())
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased()).tracking(1.4)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white.opacity(0.6))
            .padding(.leading, 11).padding(.bottom, 5)
    }

    private func sourceButton(_ title: String, _ icon: String, _ selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).font(.system(size: 14, weight: .medium))
            } icon: {
                Image(systemName: icon).frame(width: 20)
            }
            .frame(maxWidth: .infinity, minHeight: 37, alignment: .leading)
            .padding(.horizontal, 10)
            .background(selected ? ocean : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func deviceButton(_ device: String?) -> some View {
        let selected = session.device == device
        return Button { session.device = device } label: {
            HStack(spacing: 8) {
                Image(systemName: device == nil ? "square.grid.2x2" : "link")
                    .frame(width: 18)
                    .foregroundStyle(selected ? mint : .white.opacity(0.65))
                Text(device ?? "All connections")
                    .lineLimit(1).truncationMode(.middle)
                    .font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
            .background(.white.opacity(selected ? 0.105 : 0), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(device ?? "Show every connection")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var header: some View {
        let count = session.events.filter { (session.device == nil || $0.device == session.device) && $0.level != .info }.count
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    Text(session.filter == .packets ? "Packet timeline" : "Connection timeline")
                        .font(.system(size: 22, weight: .bold)).lineLimit(1).minimumScaleFactor(0.82)
                    Text(session.mode.rawValue.uppercased()).tracking(0.8)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(accent).background(accent.opacity(0.1), in: Capsule())
                }
                HStack(spacing: 7) {
                    if session.running { Circle().fill(.green).frame(width: 7) }
                    Text(session.status).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if session.running {
                Button { session.stop() } label: { Label("Stop", systemImage: "stop.fill") }
            }
            if session.mode != .idle {
                Picker("Timeline", selection: $session.filter) {
                    if session.hasPacketSource { Text("Packets").tag(Session.Filter.packets) }
                    Text("Events").tag(Session.Filter.events)
                    Text("Flagged (\(count))").tag(Session.Filter.flagged)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: session.hasPacketSource ? 252 : 176)
            }
        }
        .padding(.horizontal, 25).padding(.top, 35).padding(.bottom, 23)
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 38, weight: .medium)).foregroundStyle(accent)
            Text("Inspect a Bluetooth connection").font(.system(size: 25, weight: .semibold))
            VStack(alignment: .leading, spacing: 9) {
                Button(action: session.chooseFile) { Label("Open Trace…", systemImage: "folder") }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Text("Inspect individual packets and pairing warnings. Record your Mac in Apple PacketLogger, "
                     + "then open the .pklg file here. You can also follow a growing file.")
                let tools = "https://developer.apple.com/download/all/?q=Additional%20Tools%20for%20Xcode"
                if let url = URL(string: tools) {
                    Link("Get PacketLogger in Additional Tools for Xcode ↗", destination: url)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Button(action: session.watch) { Label("Watch Mac", systemImage: "antenna.radiowaves.left.and.right") }
                    .controlSize(.large)
                Text("See live connection, pairing and encryption changes. "
                     + "macOS reports status here. Packet headers require a trace.")
            }
        }
        .font(.system(size: 14)).lineSpacing(2).frame(maxWidth: 490, alignment: .leading)
        .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        if let device = session.device, !session.visibleSource.contains(where: { $0.device == device }) {
            return ContentUnavailableView("No recent events for this connection", systemImage: "link",
                description: Text("The filter is still active. Select All connections to see other devices."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        let watching = session.mode == .mac
        let flagged = session.filter == .flagged
        let title = flagged ? "No flagged events" : (session.running ? "Waiting for data" : "No matching records")
        let explanation = watching
            ? "Connect a device in System Settings. For packet details or LE connections that macOS omits, open a PacketLogger trace."
            : "Open a .pklg trace that includes a connection. Choose Packets to see data traffic. Discovery reports are skipped."
        return ContentUnavailableView(title, systemImage: "waveform.path.ecg",
            description: Text(flagged ? "Choose Events to see all connection events." : explanation))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}

extension Dashboard {
    private func timeline(_ rows: [Event], _ selected: Int?) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("ELAPSED").frame(width: 83, alignment: .leading)
                Text("SOURCE").frame(width: 72, alignment: .leading)
                Text("CONNECTION").frame(width: 126, alignment: .leading)
                Text(session.filter == .packets ? "PACKET" : "EVENT").frame(maxWidth: .infinity, alignment: .leading)
                if session.filter == .packets { Text("BYTES").frame(width: 46, alignment: .trailing) }
                Text("STATUS").frame(width: 80, alignment: .leading)
            }
            .font(.system(size: 10, weight: .semibold)).tracking(0.8)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 25).frame(height: 34)
            .background(Color.primary.opacity(0.045))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { event in
                            line(event, selected == event.id).id(event.id)
                        }
                    }
                }
                .onChange(of: selected, initial: true) { _, value in
                    if let value { proxy.scrollTo(value) }
                }
                .onMoveCommand { direction in
                    guard let index = rows.firstIndex(where: { $0.id == selected }) else { return }
                    if direction == .up && index > 0 { session.selection = rows[index - 1].id }
                    if direction == .down && index + 1 < rows.count { session.selection = rows[index + 1].id }
                }
            }
        }
    }

    private func line(_ event: Event, _ selected: Bool) -> some View {
        let seconds = event.time.timeIntervalSince(session.startTime ?? event.time)
        return Button { session.selection = event.id } label: {
            HStack(spacing: 12) {
                Text(String(format: "%+.3f s", seconds))
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                    .frame(width: 83, alignment: .leading).minimumScaleFactor(0.7)
                Text(event.source).foregroundStyle(accent)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .frame(width: 72, alignment: .leading)
                Text(event.device).foregroundStyle(.secondary).truncationMode(.middle)
                    .frame(width: 126, alignment: .leading)
                Text(session.filter == .packets ? event.packet?.name ?? event.title : event.title)
                    .fontWeight(selected ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if session.filter == .packets, let packet = event.packet {
                    Text("\(packet.length)").font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                }
                Label(event.level.rawValue, systemImage: event.level.icon)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(event.level.color(scheme))
                    .frame(width: 80, alignment: .leading)
            }
            .font(.system(size: 13)).lineLimit(1)
            .padding(.horizontal, 25).frame(height: 39)
            .background(selected ? accent.opacity(0.10) : .clear)
            .overlay(alignment: .leading) { if selected { Rectangle().fill(accent).frame(width: 3) } }
            .overlay(alignment: .bottom) { Color.primary.opacity(0.06).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(event.device) · \(event.title)")
    }

    private func inspector(_ event: Event) -> some View {
        ScrollView {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Image(systemName: event.level.icon).foregroundStyle(event.level.color(scheme))
                        Text(event.title).font(.system(size: 16, weight: .semibold))
                    }
                    let style = Date.FormatStyle.dateTime.hour().minute().second().secondFraction(.fractional(6))
                    let record = session.mode == .mac ? "Event" : "Record"
                    Text("\(record) #\(event.id) · \(event.source) · \(event.time.formatted(style))")
                        .font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                    if session.filter != .packets, let packet = event.packet {
                        Text(packet.name).fontWeight(.medium).foregroundStyle(accent)
                    }
                    Text(event.detail).lineSpacing(2)
                    if let advice = event.advice {
                        Label(advice, systemImage: "lightbulb").font(.system(size: 13, weight: .medium))
                    }
                    if session.mode == .mac {
                        Button("Open a trace for packet details…", action: session.chooseFile).buttonStyle(.link)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                if let packet = event.packet {
                    Divider()
                    packetFields(packet)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled).font(.system(size: 13))
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .id(event.id)
        .frame(height: event.packet == nil ? 144 : 211)
        .background(event.level.color(scheme).opacity(0.07))
        .overlay(alignment: .top) { Divider() }
    }

    private func packetFields(_ packet: PacketDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text(packet.kind).foregroundStyle(accent)
                Text(packet.direction)
                Text("\(packet.length) B")
                if let handle = packet.handle { Text("· Handle \(handle)") }
            }
            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
            HStack {
                Text("Header").foregroundStyle(.secondary)
                Text(packet.headerHex).font(.system(size: 12, weight: .medium, design: .monospaced))
            }
            .padding(.vertical, 5).padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            .help("HCI and L2CAP headers only. Payloads and keys are omitted.")
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(packet.fields.keys.sorted(), id: \.self) { key in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(key).foregroundStyle(.secondary)
                        Text(packet.fields[key] ?? "").fontWeight(.medium).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if session.hasPacketSource {
                Text("\(session.records) \(session.records == 1 ? "record" : "records")")
                Text("\(session.packets.count) \(session.packets.count == 1 ? "packet" : "packets")")
            }
            Text("\(session.events.count) \(session.events.count == 1 ? "event" : "events")")
            let dropped = session.filter == .packets ? session.droppedPackets : session.dropped
            if dropped > 0 { Text("\(dropped) older rows omitted") }
            if session.malformed > 0 { Text("\(session.malformed) malformed").foregroundStyle(.orange) }
            Spacer()
            Text(session.mode == .mac ? "macOS status only" : "↑ Sent    ↓ Received")
        }
        .font(.system(size: 12)).monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 25).frame(height: 36)
        .overlay(alignment: .top) { Divider() }
    }
}
