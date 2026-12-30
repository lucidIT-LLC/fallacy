import SwiftUI
import AppKit
import FallacyKit

/// Conductor-style Liquid Glass pairing view & sheet (`⌘7`):
/// One card per chat client with copy-ready JSON / TOML / CLI setup for `Fallacy.app/Contents/MacOS/Fallacy --mcp`.
struct ConnectChatSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ConnectChatPanel(showsDismissButton: true, onDismiss: { dismiss() })
            .frame(width: 820, height: 640)
            .background(FLColor.canvas)
            .preferredColorScheme(.dark)
    }
}

struct ConnectChatPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var showsDismissButton: Bool = false
    var onDismiss: (() -> Void)? = nil

    @State private var selectedClient: ChatClient = .cursor
    @State private var copied = false

    private var executableCommand: String {
        Bundle.main.executableURL?.path ?? "/Applications/Fallacy.app/Contents/MacOS/Fallacy"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Connect Your Chat")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(FLColor.textPrimary)
                            FLStatusChip("\(MCPServer.tools.count) Typed Tools \u{00B7} Zero Shell", systemImage: "lock.shield.fill", tone: .ready)
                        }
                        Text("Pair Claude, Claude Code, Codex, Cursor, or Grok directly to Fallacy’s single-binary `--mcp` stdio bridge.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    Spacer()
                    FLStatusChip("JSON-RPC 2.0 \u{00B7} 2025-06-18", systemImage: "checkmark.circle.fill", tone: .accent)
                    if showsDismissButton, let onDismiss {
                        Button("Done") { onDismiss() }
                            .keyboardShortcut(.defaultAction)
                    }
                }

                // Conductor-style Liquid Glass Client Selector Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            ForEach(ChatClient.allCases) { client in
                                clientGlassCard(client)
                            }
                        }
                        .padding(4)
                    }
                }

                // Main 2-column Pairing Instructions + tool inventory
                HStack(alignment: .top, spacing: 14) {
                    // Left: Step-by-step + Copyable Snippet
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("\(selectedClient.displayName) Setup", systemImage: selectedClient.systemImage)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(FLColor.textPrimary)
                            Spacer()
                            FLStatusChip(selectedClient.snippetFormatLabel, tone: .neutral)
                        }

                        Text(selectedClient.examplePrompt)
                            .font(.caption.italic())
                            .foregroundStyle(FLColor.accentText)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(FLColor.accentTint.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(selectedClient.steps().enumerated()), id: \.offset) { idx, step in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("\(idx + 1)")
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(FLColor.accentOn)
                                        .frame(width: 20, height: 20)
                                        .background(FLColor.accentFill, in: Circle())
                                    Text(step)
                                        .font(.callout)
                                        .foregroundStyle(FLColor.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(selectedClient.subtitle.uppercased())
                                    .font(.system(size: 10, weight: .bold).monospaced())
                                    .tracking(0.6)
                                    .foregroundStyle(FLColor.textMuted)
                                Spacer()
                                Text("--mcp stdio")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(FLColor.statusReady)
                            }
                            Text(selectedClient.snippet(command: executableCommand))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(FLColor.textPrimary)
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .flWell(cornerRadius: 10)
                        }

                        HStack(spacing: 10) {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(selectedClient.snippet(command: executableCommand), forType: .string)
                                copied = true
                                model.log(source: "MCP", message: "Copied \(selectedClient.displayName) --mcp snippet to clipboard.", tone: .ready)
                            } label: {
                                Label(
                                    copied ? "Copied \(selectedClient.displayName) Setup" : "Copy \(selectedClient.displayName) Setup",
                                    systemImage: copied ? "checkmark" : "doc.on.doc"
                                )
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(FLColor.accentOn)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button {
                                model.selection = .wasHoss
                            } label: {
                                Label("Open Was & HOSS Spec", systemImage: "terminal")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FLColor.textPrimary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                                    .background(FLColor.cardElevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        Text("Fallacy --mcp uses the same library folders as the app, refuses writes to Mac App Store game containers, and creates a SHA-256 BackupStore snapshot before any profile_apply write.")
                            .font(.caption)
                            .foregroundStyle(FLColor.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .flCard(cornerRadius: 14)

                    // Right: Registered 8-Tool Inventory
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("REGISTERED MCP TOOLS")
                                .font(.caption.weight(.bold))
                                .tracking(0.8)
                                .foregroundStyle(FLColor.accentText)
                            Spacer()
                            Text("App Sandbox")
                                .font(.caption2.monospaced())
                                .foregroundStyle(FLColor.textMuted)
                        }

                        ForEach(MCPServer.tools, id: \.name) { tool in
                            let isWrite = tool.accessMode.hasPrefix("Write")
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(tool.name)
                                        .font(.caption.weight(.bold).monospaced())
                                        .foregroundStyle(FLColor.textPrimary)
                                    Spacer()
                                    FLStatusChip(tool.accessMode, tone: isWrite ? .warn : .ready)
                                }
                                Text(tool.description)
                                    .font(.caption2)
                                    .foregroundStyle(FLColor.textSecondary)
                                    .lineLimit(2)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .flWell(cornerRadius: 9)
                        }
                    }
                    .padding(14)
                    .frame(width: 340, alignment: .leading)
                    .flCard(cornerRadius: 14)
                }
            }
            .padding(20)
        }
        .background(FLColor.canvas)
    }

    @ViewBuilder
    private func clientGlassCard(_ client: ChatClient) -> some View {
        let active = selectedClient == client
        let cardContent = Button {
            selectedClient = client
            copied = false
        } label: {
            VStack(spacing: 6) {
                Image(systemName: client.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(active ? FLColor.accentOn : FLColor.accentFill)
                Text(client.displayName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(active ? FLColor.accentOn : FLColor.textPrimary)
                Text(client.snippetFormatLabel)
                    .font(.system(size: 9, weight: .semibold).monospaced())
                    .foregroundStyle(active ? FLColor.accentOn.opacity(0.85) : FLColor.textMuted)
            }
            .frame(width: 122, height: 76)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])

        if reduceTransparency || contrast == .increased {
            cardContent
                .background(
                    active ? FLColor.accentFill : FLColor.cardSurface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(active ? FLColor.accentFill : FLColor.hairline, lineWidth: 1)
                )
        } else {
            cardContent
                .background(
                    active ? FLColor.accentFill : Color.clear,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .glassEffect(
                    active ? .regular.tint(FLColor.accentFill) : .regular,
                    in: .rect(cornerRadius: 14)
                )
        }
    }
}
