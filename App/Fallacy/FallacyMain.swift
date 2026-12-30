import SwiftUI
import AppKit
import FallacyKit

/// Single binary, dual front door:
/// - `Fallacy --mcp` runs the zero-dependency JSON-RPC 2.0 stdio MCP server.
/// - Standard launch opens the macOS 27 Gamer HUD.
@main
@MainActor
enum FallacyMain {
    static func main() {
        if CommandLine.arguments.contains("--mcp") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
            Task {
                await MCPStdioRunner.run(version: version)
                exit(0)
            }
            dispatchMain()
        } else {
            FallacyApp.main()
        }
    }
}

struct FallacyApp: App {
    @State private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Fallacy\u{2122} \u{2014} Game Tuner for Apple Silicon") {
            ContentView()
                .environment(model)
                .tint(FLColor.accentFill)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1120, minHeight: 720)
                .task {
                    model.start()
                    handleAutomationFlags()
                }
        }
        .defaultSize(width: 1380, height: 840)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Fallacy\u{2122}") { openWindow(id: AboutView.windowID) }
            }
            CommandGroup(after: .newItem) {
                Button("Add Library Folder\u{2026}") { model.addLibraryFolder() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Refresh Live Telemetry") { model.refreshTelemetry() }
                    .keyboardShortcut("r", modifiers: .command)
            }
            CommandMenu("HUD") {
                ForEach(HUDDestination.allCases) { dest in
                    Button(dest.title) { model.selection = dest }
                        .keyboardShortcut(KeyEquivalent(dest.shortcutDigit), modifiers: .command)
                }
                Divider()
                Button(model.showConsoleDrawer ? "Hide Was / MCP Console" : "Show Was / MCP Console") {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.showConsoleDrawer.toggle()
                    }
                }
                .keyboardShortcut("j", modifiers: .command)
            }
            CommandGroup(replacing: .help) {
                Button("About Fallacy\u{2122}") { openWindow(id: AboutView.windowID) }
                    .keyboardShortcut("?", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(.dark)
        }

        Window("About Fallacy\u{2122}", id: AboutView.windowID) {
            AboutView()
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
    }

    private func handleAutomationFlags() {
        let args = ProcessInfo.processInfo.arguments
        if let captureArg = args.first(where: { $0.hasPrefix("--capture-out=") }) {
            let outPath = String(captureArg.dropFirst("--capture-out=".count))
            Task { @MainActor in
                // Allow SwiftUI + Liquid Glass chrome to lay out cleanly before capturing.
                try? await Task.sleep(for: .milliseconds(900))
                if let window = NSApp.windows.first(where: { $0.isVisible }),
                   let contentView = window.contentView {
                    window.displayIfNeeded()
                    let bounds = contentView.bounds
                    if let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) {
                        contentView.cacheDisplay(in: bounds, to: rep)
                        if let png = rep.representation(using: .png, properties: [:]) {
                            let url = URL(fileURLWithPath: outPath)
                            try? FileManager.default.createDirectory(
                                at: url.deletingLastPathComponent(),
                                withIntermediateDirectories: true
                            )
                            try? png.write(to: url, options: .atomic)
                        }
                    }
                }
                if args.contains("--exit-after-capture") {
                    try? await Task.sleep(for: .milliseconds(150))
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
