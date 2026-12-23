import SwiftUI

struct PairtrailApp: App {
    @StateObject private var session = Session()
    @AppStorage("automaticUpdateChecks") private var automaticChecks = true
    var body: some Scene {
        Window("Pairtrail", id: "main") {
            Dashboard(session: session)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    if CommandLine.arguments.contains("--stdin") { session.open(nil) }
                }
                .onDisappear { session.stop() }
                .onOpenURL { url in if url.isFileURL { session.open(url) } }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 710)
        .commands {
            CommandGroup(after: .appInfo) {
                Toggle("Check for Updates Automatically", isOn: $automaticChecks)
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Trace…") { session.chooseFile() }.keyboardShortcut("o")
                Button("Watch Mac") { session.watch() }.keyboardShortcut("m", modifiers: [.command, .shift])
                if session.demoEnabled {
                    Button("Show Demo") { session.demo() }.keyboardShortcut("d", modifiers: [.command, .shift])
                }
                Button("Stop") { session.stop() }.keyboardShortcut(".").disabled(!session.running)
            }
        }
        Settings {
            PairtrailSettings(session: session)
        }
    }
}

struct PairtrailSettings: View {
    @ObservedObject var session: Session
    @AppStorage("automaticUpdateChecks") private var automaticChecks = true

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Pairtrail \(Release.current)").fontWeight(.semibold)
                    Spacer()
                    Button("Check for Updates Now") { Task { await session.checkForUpdates() } }
                        .disabled(session.checkingForUpdates)
                }
                if session.checkingForUpdates {
                    ProgressView("Checking GitHub…").controlSize(.small)
                } else if let message = session.updateStatus {
                    Text(message).foregroundStyle(.secondary)
                } else if let version = session.availableVersion,
                          let url = URL(string: "\(Release.repository)/releases/tag/v\(version)") {
                    Link("Pairtrail \(version) available ↗", destination: url)
                    Text("Run pairtrail update in Terminal to install.").textSelection(.enabled)
                }
            }
            Section {
                Toggle("Show demo data", isOn: $session.demoEnabled)
                Text("Load a sample on launch. Turn this off to clear it and hide Show Demo. "
                     + "Your traces and live sessions stay open.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Toggle("Check for updates automatically", isOn: $automaticChecks)
                Text("Check GitHub once a day. Device information and packet data stay on this Mac.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped).frame(width: 445, height: 355)
    }
}
