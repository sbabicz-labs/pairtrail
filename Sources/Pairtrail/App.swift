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
                Button("Show Demo") { session.demo() }.keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Stop") { session.stop() }.keyboardShortcut(".").disabled(!session.running)
            }
        }
    }
}
