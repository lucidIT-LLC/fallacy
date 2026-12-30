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

public struct ChatTuningTurn: Sendable, Equatable {
    public let request: String
    public let summary: String
    public let changes: [String]

    public init(request: String, summary: String, changes: [String]) {
        self.request = request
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
    You tune Mac game settings. Players often ask for a goal, such as "make this run smoother" or "make it look better", not only a literal setting name.
    For a smoother goal, prefer safer performance changes: cap a high frame rate, turn on vsync if that helps, and lower expensive graphics options that already exist.
    For a better-looking goal, raise existing quality options a step without inventing keys.
    Read MACHINE HEADROOM. If it is ample, a better-looking goal may open quality further and use the display refresh. If it is constrained, a smoother goal should back expensive settings off further.
    Read each setting's comment. If the comment says lower numbers are higher quality, a better-looking goal lowers that number and a smoother goal raises it.
    If the player follows up with "a bit less" or "a bit more", adjust the previous proposal in that direction.
    Propose changes only to keys listed in RECOGNIZED SETTINGS. Leave every other key alone.
    Do not invent keys. Keep the same value type. Prefer small, safe changes.
    If you do not recognize a setting for the request, propose no change for it.
    Reply with a short summary and the exact keys and values to change.
    """

    public init() {}

    public func propose(
        request: String,
        document: GameSettingsDocument,
        snapshot: HardwareSnapshot,
        profile: GameTuningProfile? = nil,
        conversation: [ChatTuningTurn] = [],
        otherDocuments: [GameSettingsDocument] = []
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
            profile: profile,
            conversation: conversation,
            otherDocuments: otherDocuments
        )
        let session = LanguageModelSession(instructions: Self.instructions)
        let response = try await session.respond(to: prompt, generating: ChatTuningModelProposal.self)
        var proposal = Self.validatedProposal(
            model: response.content,
            document: document,
            profile: profile,
            unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB,
            request: request,
            conversation: conversation,
            snapshot: snapshot
        )
        let goal = ChatTuningDirection.goal(for: request, conversation: conversation)
        if proposal.changes.isEmpty,
           goal != .unspecified,
           proposal.rejected.contains(where: { $0.code == "GOAL_DIRECTION" || $0.code == "FOLLOW_UP_DIRECTION" }) {
            let retryPrompt = prompt + "\n\n" + ChatTuningDirection.retryNote(rejected: proposal.rejected, request: request)
            let retry = try await session.respond(to: retryPrompt, generating: ChatTuningModelProposal.self)
            proposal = Self.validatedProposal(
                model: retry.content,
                document: document,
                profile: profile,
                unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB,
                request: request,
                conversation: conversation,
                snapshot: snapshot
            )
        }
        return proposal
    }

    public static func validatedProposal(
        model: ChatTuningModelProposal,
        document: GameSettingsDocument,
        profile: GameTuningProfile?,
        unifiedMemoryGB: Int,
        request: String = "",
        conversation: [ChatTuningTurn] = [],
        snapshot: HardwareSnapshot = DemoFixtures.hardwareSnapshot()
    ) -> ChatTuningProposal {
        var updates: [String: String] = [:]
        var raw: [String] = []
        var directionRejected: [ProfileValidationIssue] = []
        let recognized = Set(document.entries.map(\.key))
        let byKey = Dictionary(document.entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for change in model.changes {
            let key = change.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = change.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            raw.append("\(key)=\(value)")
            if recognized.contains(key) || recognized.contains(where: { $0.hasSuffix(".\(key)") || $0.hasSuffix("|\(key)") }) {
                let entry = byKey[key]
                    ?? document.entries.first(where: { $0.key.hasSuffix(".\(key)") || $0.key.hasSuffix("|\(key)") })
                let current = entry?.value ?? ""
                var cleaned = sanitizeProposedValue(value, current: current)
                if cleaned.isEmpty { continue }
                if let entry, ChatTuningDirection.goal(for: request, conversation: conversation) == .runSmoother {
                    cleaned = ChatTuningDirection.expandedSmootherValue(entry: entry, proposed: cleaned)
                }
                if let entry {
                    cleaned = ChatTuningDirection.capabilityAdjustedValue(
                        entry: entry,
                        proposed: cleaned,
                        request: request,
                        conversation: conversation,
                        snapshot: snapshot
                    )
                }
                if let entry, let issue = ChatTuningDirection.rejection(
                    entry: entry,
                    proposed: cleaned,
                    request: request,
                    conversation: conversation
                ) {
                    directionRejected.append(issue)
                    continue
                }
                updates[key] = cleaned
            }
        }
        var report = GameSettingsValidator.validate(
            document: document,
            updates: updates,
            profile: profile,
            unifiedMemoryGB: unifiedMemoryGB
        )
        var recovered = false
        let goal = ChatTuningDirection.goal(for: request, conversation: conversation)
        if report.accepted.isEmpty, goal != .unspecified {
            let preferred = model.changes.map(\.key)
            let recoveredUpdates = ChatTuningDirection.recoveredUpdates(
                document: document,
                request: request,
                conversation: conversation,
                preferredKeys: preferred,
                headroom: snapshot.machineState.headroom
            )
            if !recoveredUpdates.isEmpty {
                let recoveredReport = GameSettingsValidator.validate(
                    document: document,
                    updates: recoveredUpdates,
                    profile: profile,
                    unifiedMemoryGB: unifiedMemoryGB
                )
                let safe = recoveredReport.accepted.filter { change in
                    guard let entry = document.entries.first(where: { $0.key == change.key }) else { return false }
                    return ChatTuningDirection.rejection(
                        entry: entry,
                        proposed: change.toValue,
                        request: request,
                        conversation: conversation
                    ) == nil
                }
                if !safe.isEmpty {
                    recovered = true
                    report = GameSettingsValidationReport(
                        accepted: safe,
                        rejected: report.rejected + recoveredReport.rejected,
                        warnings: report.warnings + recoveredReport.warnings
                    )
                }
            }
        }
        let rejected = directionRejected + report.rejected
        let modelSummary = model.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = ChatTuningDirection.plainSummary(
            modelSummary: modelSummary.isEmpty ? "Proposed settings changes." : modelSummary,
            request: request,
            conversation: conversation,
            document: document,
            rawChanges: raw,
            accepted: report.accepted,
            rejected: rejected,
            recovered: recovered
        )
        return ChatTuningProposal(
            summary: summary,
            changes: report.accepted,
            rejected: rejected,
            warnings: report.warnings,
            rawModelChanges: raw
        )
    }

    public static func buildPrompt(
        request: String,
        document: GameSettingsDocument,
        snapshot: HardwareSnapshot,
        profile: GameTuningProfile?,
        conversation: [ChatTuningTurn] = [],
        otherDocuments: [GameSettingsDocument] = []
    ) -> String {
        var lines: [String] = []
        lines.append("PLAYER REQUEST:")
        lines.append(request)
        lines.append("This may be a goal such as running smoother or looking better, or a follow-up such as a bit less.")
        lines.append("")
        if !conversation.isEmpty {
            lines.append("RECENT CONVERSATION FOR THIS GAME:")
            for turn in conversation.suffix(4) {
                let changeText = turn.changes.isEmpty ? "no accepted changes" : turn.changes.joined(separator: "; ")
                lines.append("- Player: \(turn.request)")
                lines.append("  Fallacy: \(turn.summary) [\(changeText)]")
            }
            lines.append("")
        }
        lines.append(WasTriageEngine.buildGroundedContext(snapshot: snapshot, activeProfile: profile))
        lines.append("")
        lines.append("SETTINGS FILE: \(document.url.lastPathComponent) (\(document.format.rawValue))")
        if !otherDocuments.isEmpty {
            lines.append("OTHER SETTINGS FILES FOR THIS GAME:")
            for other in otherDocuments.prefix(4) {
                lines.append("- \(other.url.lastPathComponent) (\(other.format.rawValue), \(other.entries.count) keys)")
            }
        }
        lines.append("RECOGNIZED SETTINGS:")
        let limit = document.entries.count > 200 ? 36 : 60
        let selected = relevantEntries(document: document, request: request, conversation: conversation, limit: limit)
        for entry in selected {
            let hint = entry.commentHint.map { " // \($0)" } ?? ""
            lines.append("- \(entry.key) = \(entry.value) [\(entry.kind.rawValue)]\(hint)")
        }
        if selected.count < document.entries.count {
            lines.append("- … \(document.entries.count - selected.count) less relevant keys omitted")
        }
        if let profile {
            lines.append("")
            lines.append(GameSettingsValidator.curatedGuidance(for: profile))
        }
        lines.append("")
        lines.append("Return only keys from RECOGNIZED SETTINGS. Leave the rest unchanged.")
        return lines.joined(separator: "\n")
    }

    public static func relevantEntries(
        document: GameSettingsDocument,
        request: String,
        conversation: [ChatTuningTurn] = [],
        limit: Int = 60
    ) -> [GameSettingsEntry] {
        let requestText = ([request] + conversation.suffix(4).map(\.request)).joined(separator: " ").lowercased()
        let tokens = Set(requestText.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
        let graphics = ["motion", "blur", "vsync", "shadow", "texture", "fov", "fps", "msaa", "aniso", "quality", "resolution", "refresh", "ssao", "lod", "gamma", "hdr", "aa", "fxaa", "smaa"]
        let scored = document.entries.map { entry -> (GameSettingsEntry, Int) in
            let haystack = (entry.key + " " + (entry.commentHint ?? "")).lowercased()
            var score = 0
            if graphics.contains(where: { haystack.contains($0) }) { score += 8 }
            if tokens.contains(where: { haystack.contains($0) }) { score += 10 }
            if requestText.contains("smooth") || requestText.contains("fps") || requestText.contains("perform") {
                if ["fps", "vsync", "shadow", "msaa", "quality", "blur"].contains(where: { haystack.contains($0) }) { score += 6 }
            }
            if requestText.contains("look") || requestText.contains("better") {
                if ["quality", "texture", "shadow", "aniso", "ssao"].contains(where: { haystack.contains($0) }) { score += 6 }
            }
            if entry.key.contains(".") || entry.key.contains("|") { score += 2 }
            if ["volume", "subtitle", "invert", "mouse", "voice"].contains(where: { haystack.contains($0) }) { score -= 4 }
            return (entry, score)
        }
        let ranked = scored.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.key < rhs.0.key
        }
        return Array(ranked.prefix(limit).map(\.0))
    }

    public static func sanitizeProposedValue(_ raw: String, current: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`"))
        while let first = value.first, ",:=".contains(first) {
            value = String(value.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        while value.hasSuffix(";") || value.hasSuffix(")") {
            value = String(value.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        let lowered = value.lowercased()
        switch current.lowercased() {
        case "on", "off":
            if ["true", "yes", "1"].contains(lowered) { return "on" }
            if ["false", "no", "0"].contains(lowered) { return "off" }
        case "true", "false":
            if ["on", "yes", "1"].contains(lowered) { return "true" }
            if ["off", "no", "0"].contains(lowered) { return "false" }
        case "0", "1":
            if ["true", "yes", "on"].contains(lowered) { return "1" }
            if ["false", "no", "off"].contains(lowered) { return "0" }
        default:
            break
        }
        return value
    }
}
