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
    @State private var available: String?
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
                if rows.isEmpty {
                    emptyState
                } else {
                    timeline(rows, selection?.id)
                    if let selection { inspector(selection) }
                }
                footer
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .tint(accent)
        .task(id: automaticChecks) {
            available = automaticChecks ? await Updates.notice() : nil
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(mint)
                Text("Pairtrail").font(.system(size: 23, weight: .bold, design: .rounded))
            }
            .padding(.leading, 10).padding(.bottom, 26)

            section("Source")
            sourceButton("Watch Mac", "antenna.radiowaves.left.and.right", session.mode == .mac, session.watch)
            sourceButton("Open Trace…", "folder", session.mode == .trace, session.chooseFile)
            sourceButton("Show Demo", "play.circle", session.mode == .demo, session.demo)
            Divider().overlay(.white.opacity(0.08)).padding(.vertical, 19)
            section("Connections")
            ScrollView {
                LazyVStack(spacing: 4) {
                    deviceButton(nil)
                    ForEach(session.devices, id: \.self) { deviceButton($0) }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                if let available, let url = URL(string: "\(Release.repository)/releases/tag/v\(available)") {
                    Link("Update to \(available) available ↗", destination: url)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(mint)
                        .help("Run pairtrail update in Terminal.")
                        .padding(.bottom, 8)
                }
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
                    Text("Connection timeline").font(.system(size: 23, weight: .bold))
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
            Picker("Filter events", selection: $session.flaggedOnly) {
                Text("All events").tag(false)
                Text("Flagged (\(count))").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 191)
        }
        .padding(.horizontal, 25).padding(.top, 35).padding(.bottom, 23)
    }

    private var emptyState: some View {
        if let device = session.device, !session.events.contains(where: { $0.device == device }) {
            return ContentUnavailableView("No recent events for this connection", systemImage: "link",
                description: Text("The filter is still active. Select All connections to see other devices."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        let watching = session.mode == .mac
        let title = session.flaggedOnly ? "No flagged events" : (session.running ? "Waiting for events" : "No connection events")
        let explanation = watching
            ? "Connect a device in System Settings. For packet details or LE connections that macOS omits, open a PacketLogger trace."
            : "Choose a .pklg file that includes a connection, or try the built-in demo. Discovery traffic is ignored."
        return ContentUnavailableView(title, systemImage: "waveform.path.ecg",
            description: Text(session.flaggedOnly ? "Select All events to see the complete timeline." : explanation))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func timeline(_ rows: [Event], _ selected: Int?) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("ELAPSED").frame(width: 83, alignment: .leading)
                Text("SOURCE").frame(width: 72, alignment: .leading)
                Text("CONNECTION").frame(width: 126, alignment: .leading)
                Text("EVENT").frame(maxWidth: .infinity, alignment: .leading)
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
        let seconds = event.time.timeIntervalSince(session.events.first?.time ?? event.time)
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
                Text(event.title).fontWeight(selected ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: event.level.icon).foregroundStyle(event.level.color(scheme))
                Text(event.title).font(.system(size: 17, weight: .semibold))
                Spacer()
                Text("\(session.mode == .mac ? "Event" : "Record") #\(event.id)  ·  \(event.source)")
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
            }
            Text(event.detail).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            if let advice = event.advice {
                Label(advice, systemImage: "lightbulb")
                    .font(.system(size: 13, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled).font(.system(size: 14))
        .padding(.horizontal, 25).padding(.vertical, 19)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .background(event.level.color(scheme).opacity(0.07))
        .overlay(alignment: .top) { Divider() }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if session.mode != .mac { Text("\(session.records) records") }
            Text("\(session.events.count) events")
            if session.dropped > 0 { Text("\(session.dropped) older events omitted") }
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
