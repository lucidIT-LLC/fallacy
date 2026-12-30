import Foundation
import FoundationModels

@Generable
public struct ChatTuningModelChange: Sendable {
    public var key: String
    public var value: String
    public var reason: String

    public init(key: String = "", value: String = "", reason: String = "") {
        self.key = key
        self.value = value
        self.reason = reason
    }
}

@Generable
public struct ChatTuningModelProposal: Sendable {
    public var summary: String
    public var changes: [ChatTuningModelChange]

    public init(summary: String = "", changes: [ChatTuningModelChange] = []) {
        self.summary = summary
        self.changes = changes
    }
}

public struct ChatTuningProposal: Sendable, Equatable {
    public let summary: String
    public let changes: [GameSettingsChange]
    public let rejected: [ProfileValidationIssue]
    public let warnings: [ProfileValidationIssue]
    public let rawModelChanges: [String]

    public init(
        summary: String,
        changes: [GameSettingsChange],
        rejected: [ProfileValidationIssue],
        warnings: [ProfileValidationIssue],
        rawModelChanges: [String]
    ) {
        self.summary = summary
        self.changes = changes
        self.rejected = rejected
        self.warnings = warnings
        self.rawModelChanges = rawModelChanges
    }
}

public enum ChatTuningError: Error, LocalizedError, Sendable, Equatable {
    case unavailable
    case emptyProposal
    case unreadableSettings(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            "Chat tuning needs Apple Intelligence on this Mac."
        case .emptyProposal:
            "Apple Intelligence did not propose a recognized settings change."
        case .unreadableSettings(let message):
            message
        }
    }
}

/// In-app chat tuning driven only by on-device Apple Foundation Models.
public struct ChatTuningEngine: Sendable {
    public static let instructions = """
    You tune Mac game settings. Propose changes only to keys listed in RECOGNIZED SETTINGS.
    Leave every other key alone. Do not invent keys. Keep the same value type.
    Prefer small, safe graphics and display changes that match the player's request.
    If you do not recognize a setting for the request, propose no change for it.
    Reply with a short summary and the exact keys and values to change.
    """

    public init() {}

    public func propose(
        request: String,
        document: GameSettingsDocument,
        snapshot: HardwareSnapshot,
        profile: GameTuningProfile? = nil
    ) async throws -> ChatTuningProposal {
        guard WasOnDeviceModel.isAvailable else {
            throw ChatTuningError.unavailable
        }
        guard document.isReadable else {
            throw ChatTuningError.unreadableSettings(
                document.unavailableReason ?? "These settings are binary or encrypted."
            )
        }

        let prompt = Self.buildPrompt(
            request: request,
            document: document,
            snapshot: snapshot,
            profile: profile
        )
        let session = LanguageModelSession(instructions: Self.instructions)
        let response = try await session.respond(to: prompt, generating: ChatTuningModelProposal.self)
        return Self.validatedProposal(
            model: response.content,
            document: document,
            profile: profile,
            unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB
        )
    }

    public static func validatedProposal(
        model: ChatTuningModelProposal,
        document: GameSettingsDocument,
        profile: GameTuningProfile?,
        unifiedMemoryGB: Int
    ) -> ChatTuningProposal {
        var updates: [String: String] = [:]
        var raw: [String] = []
        let recognized = Set(document.entries.map(\.key))
        for change in model.changes {
            let key = change.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = change.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            raw.append("\(key)=\(value)")
            if recognized.contains(key) || recognized.contains(where: { $0.hasSuffix(".\(key)") || $0.hasSuffix("|\(key)") }) {
                updates[key] = value
            }
        }
        let report = GameSettingsValidator.validate(
            document: document,
            updates: updates,
            profile: profile,
            unifiedMemoryGB: unifiedMemoryGB
        )
        let summary = model.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatTuningProposal(
            summary: summary.isEmpty ? "Proposed settings changes." : summary,
            changes: report.accepted,
            rejected: report.rejected,
            warnings: report.warnings,
            rawModelChanges: raw
        )
    }

    public static func buildPrompt(
        request: String,
        document: GameSettingsDocument,
        snapshot: HardwareSnapshot,
        profile: GameTuningProfile?
    ) -> String {
        var lines: [String] = []
        lines.append("PLAYER REQUEST:")
        lines.append(request)
        lines.append("")
        lines.append(WasTriageEngine.buildGroundedContext(snapshot: snapshot, activeProfile: profile))
        lines.append("")
        lines.append("SETTINGS FILE: \(document.url.lastPathComponent) (\(document.format.rawValue))")
        lines.append("RECOGNIZED SETTINGS:")
        let listed = document.entries.filter { !$0.key.contains(".") && !$0.key.contains("|") }
        let keys = listed.isEmpty ? document.entries : listed
        for entry in keys.prefix(80) {
            let hint = entry.commentHint.map { " // \($0)" } ?? ""
            lines.append("- \(entry.key) = \(entry.value) [\(entry.kind.rawValue)]\(hint)")
        }
        if keys.count > 80 {
            lines.append("- … \(keys.count - 80) more recognized keys omitted")
        }
        if let profile {
            lines.append("")
            lines.append(GameSettingsValidator.curatedGuidance(for: profile))
        }
        lines.append("")
        lines.append("Return only keys from RECOGNIZED SETTINGS. Leave the rest unchanged.")
        return lines.joined(separator: "\n")
    }
}
