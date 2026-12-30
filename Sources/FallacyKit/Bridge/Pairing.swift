import Foundation

public enum ChatClient: String, CaseIterable, Identifiable, Sendable {
    case claudeDesktop
    case claudeCode
    case codex
    case cursor
    case grok

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claudeDesktop: "Claude"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .grok: "Grok"
        }
    }

    public var subtitle: String {
        switch self {
        case .claudeDesktop: "claude_desktop_config.json"
        case .claudeCode: "CLI user-scope registration"
        case .codex: "~/.codex/config.toml"
        case .cursor: "Cursor MCP JSON"
        case .grok: "Local stdio MCP config"
        }
    }

    public var systemImage: String {
        switch self {
        case .claudeDesktop: "bubble.left.and.bubble.right"
        case .claudeCode: "chevron.left.forwardslash.chevron.right"
        case .codex: "terminal"
        case .cursor: "cursorarrow.rays"
        case .grok: "sparkles"
        }
    }

    public var snippetFormatLabel: String {
        switch self {
        case .claudeDesktop, .cursor, .grok: "JSON"
        case .codex: "TOML"
        case .claudeCode: "Shell CLI"
        }
    }

    public var examplePrompt: String {
        "“Use Fallacy’s hardware_snapshot and profile_preview for rdr2, then check rosetta_audit across my game folders.”"
    }

    public func steps() -> [String] {
        switch self {
        case .claudeDesktop:
            return [
                "Open Claude → Settings → Developer → Edit Config (claude_desktop_config.json).",
                "Paste the mcpServers JSON entry below pointing at Fallacy’s single-binary --mcp entrypoint.",
                "Relaunch Claude Desktop — Fallacy’s typed tools appear with zero shell access.",
            ]
        case .claudeCode:
            return [
                "Run the command below in Terminal to register Fallacy at user scope.",
                "Launch Claude Code and run /mcp to verify Fallacy’s typed tools are connected.",
            ]
        case .codex:
            return [
                "Add the [mcp_servers.fallacy] TOML block below to ~/.codex/config.toml.",
                "Start a Codex chat with Was and invoke hardware_snapshot, library_scan, or profile_preview.",
            ]
        case .cursor:
            return [
                "Open Cursor Settings → Tools & MCP → Add Custom MCP Server (~/.cursor/mcp.json).",
                "Paste the JSON entry below pointing to Fallacy.app/Contents/MacOS/Fallacy --mcp.",
                "Load skills/fallacy-was-triage/SKILL.md so Was runs guarded diffs + SHA-256 backups.",
            ]
        case .grok:
            return [
                "Register Fallacy as a local stdio MCP server using the JSON entry below.",
                "Ground tuning and OS28 diagnostics in live hardware_snapshot and game_inspect payloads.",
            ]
        }
    }

    public func snippet(command: String) -> String {
        switch self {
        case .claudeDesktop, .cursor, .grok:
            return """
            {
              "mcpServers": {
                "fallacy": {
                  "command": "\(command)",
                  "args": ["--mcp"]
                }
              }
            }
            """
        case .codex:
            return """
            [mcp_servers.fallacy]
            command = "\(command)"
            args = ["--mcp"]
            """
        case .claudeCode:
            return "claude mcp add --scope user fallacy -- \"\(command)\" --mcp"
        }
    }
}
