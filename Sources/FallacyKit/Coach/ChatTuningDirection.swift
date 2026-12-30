import Foundation

/// Code-side check that a goal request cannot accept a change in the wrong direction.
public enum ChatTuningDirection {
    public enum Goal: String, Sendable, Equatable {
        case lookBetter
        case runSmoother
        case followUpLess
        case followUpMore
        case unspecified
    }

    public enum QualitySense: String, Sendable, Equatable {
        /// A larger number or a later quality word looks better and usually costs more.
        case higherLooksBetter
        /// A smaller number looks better, such as dropped mips or LODs.
        case lowerLooksBetter
        case unknown
    }

    public static func goal(for request: String, conversation: [ChatTuningTurn] = []) -> Goal {
        let text = request.lowercased()
        if text.contains("a bit less") || text.contains("bit less") || text == "less" || text.contains("not as much") {
            return .followUpLess
        }
        if text.contains("a bit more") || text.contains("bit more") || text == "more" {
            return .followUpMore
        }
        if text.contains("smooth") || text.contains("faster") || text.contains("performance") || text.contains("fps") {
            return .runSmoother
        }
        if text.contains("look better") || text.contains("looks better") || text.contains("prettier") || (text.contains("look") && text.contains("better")) {
            return .lookBetter
        }
        _ = conversation
        return .unspecified
    }

    public static func qualitySense(for entry: GameSettingsEntry) -> QualitySense {
        let hint = (entry.commentHint ?? "").lowercased()
        if hint.contains("lower numbers are higher quality")
            || hint.contains("lower number are higher quality")
            || hint.contains("lower is higher quality")
            || hint.contains("lower numbers are better")
            || hint.contains("mips to drop")
            || hint.contains("lod's to drop")
            || hint.contains("lods to drop") {
            return .lowerLooksBetter
        }
        if hint.contains("higher numbers are higher quality") || hint.contains("higher is higher quality") {
            return .higherLooksBetter
        }

        let key = entry.key.lowercased()
        if key.contains("picmip") || key.contains("rootlod") || key.contains("disable") {
            return .lowerLooksBetter
        }
        let heavy = [
            "msaa", "antialias", "aaquality", "aniso", "hdr", "shadow", "quality",
            "ssao", "motionblur", "motion_blur", "waterforce", "reflectentit", "texture",
        ]
        if heavy.contains(where: { key.contains($0) }) {
            return .higherLooksBetter
        }
        if qualityRank(entry.value) != nil {
            return .higherLooksBetter
        }
        return .unknown
    }

    public static func rejection(
        entry: GameSettingsEntry,
        proposed: String,
        request: String,
        conversation: [ChatTuningTurn]
    ) -> ProfileValidationIssue? {
        let goal = goal(for: request, conversation: conversation)
        switch goal {
        case .unspecified:
            return nil
        case .lookBetter:
            if movesTowardWorseLooks(entry: entry, proposed: proposed) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) would look worse for a better-looking request. Fallacy left it alone.")
            }
        case .runSmoother:
            if movesTowardHeavier(entry: entry, proposed: proposed) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) would make the game heavier for a smoother request. Fallacy left it alone.")
            }
        case .followUpLess:
            if conversation.last != nil, previousAcceptedChanges(in: conversation).isEmpty {
                return issue(entry: entry, proposed: proposed, message: "There is no previous change to reduce. Fallacy left \(entry.key) alone.")
            }
            if repeatsOrExceedsPrevious(entry: entry, proposed: proposed, conversation: conversation, more: false) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) repeats or goes past the previous proposal. A bit less has to reduce that proposal.")
            }
            if let previous = previousGoal(in: conversation), previous == .lookBetter, movesTowardBetterLooks(entry: entry, proposed: proposed) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) keeps raising quality after a request for a bit less.")
            }
            if let previous = previousGoal(in: conversation), previous == .runSmoother, movesTowardPerformance(entry: entry, proposed: proposed) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) keeps cutting performance settings after a request for a bit less.")
            }
        case .followUpMore:
            if repeatsOrExceedsPrevious(entry: entry, proposed: proposed, conversation: conversation, more: true) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) does not go further than the previous proposal.")
            }
        }
        return nil
    }

    public static func plainSummary(
        modelSummary: String,
        request: String,
        conversation: [ChatTuningTurn],
        document: GameSettingsDocument,
        rawChanges: [String],
        accepted: [GameSettingsChange],
        rejected: [ProfileValidationIssue]
    ) -> String {
        let goal = goal(for: request, conversation: conversation)
        guard goal != .unspecified else { return modelSummary }
        if !accepted.isEmpty { return modelSummary }

        if goal == .followUpLess, previousAcceptedChanges(in: conversation).isEmpty {
            return "There is no previous change to reduce. Nothing useful can change."
        }

        let proposedAlreadyCurrent = rawChanges.contains { raw in
            guard let parsed = splitRaw(raw) else { return false }
            let current = document.valuesByKey[parsed.key]
                ?? document.entries.first(where: { $0.key.hasSuffix(".\(parsed.key)") || $0.key.hasSuffix("|\(parsed.key)") })?.value
            guard let current else { return false }
            let cleaned = ChatTuningEngine.sanitizeProposedValue(parsed.value, current: current)
            return cleaned == current
        }
        if proposedAlreadyCurrent && rejected.isEmpty {
            return "Those settings are already at that end. Nothing useful can change."
        }
        if rejected.contains(where: { $0.code == "GOAL_DIRECTION" || $0.code == "FOLLOW_UP_DIRECTION" }) {
            return "The proposed changes went the wrong way for that request, so Fallacy left them alone. Nothing useful can change."
        }
        return "Nothing useful can change for that request with the settings Fallacy can see."
    }

    private static func issue(entry: GameSettingsEntry, proposed: String, message: String) -> ProfileValidationIssue {
        let code = message.contains("previous") || message.contains("bit less") ? "FOLLOW_UP_DIRECTION" : "GOAL_DIRECTION"
        return ProfileValidationIssue(
            severity: .error,
            code: code,
            knobID: entry.key,
            message: message
        )
    }

    private static func movesTowardWorseLooks(entry: GameSettingsEntry, proposed: String) -> Bool {
        guard let delta = orderedDelta(from: entry.value, to: proposed) else { return false }
        switch qualitySense(for: entry) {
        case .higherLooksBetter:
            return delta < 0
        case .lowerLooksBetter:
            return delta > 0
        case .unknown:
            return false
        }
    }

    private static func movesTowardBetterLooks(entry: GameSettingsEntry, proposed: String) -> Bool {
        guard let delta = orderedDelta(from: entry.value, to: proposed) else { return false }
        switch qualitySense(for: entry) {
        case .higherLooksBetter:
            return delta > 0
        case .lowerLooksBetter:
            return delta < 0
        case .unknown:
            return false
        }
    }

    private static func movesTowardHeavier(entry: GameSettingsEntry, proposed: String) -> Bool {
        movesTowardBetterLooks(entry: entry, proposed: proposed)
    }

    private static func movesTowardPerformance(entry: GameSettingsEntry, proposed: String) -> Bool {
        let key = entry.key.lowercased()
        if key.contains("fps") || key.contains("vsync") { return false }
        return movesTowardWorseLooks(entry: entry, proposed: proposed)
    }

    private static func repeatsOrExceedsPrevious(
        entry: GameSettingsEntry,
        proposed: String,
        conversation: [ChatTuningTurn],
        more: Bool
    ) -> Bool {
        guard let previous = previousAcceptedChanges(in: conversation).first(where: { $0.key == entry.key }) else {
            return false
        }
        guard let previousDelta = orderedDelta(from: previous.from, to: previous.to),
              let newDelta = orderedDelta(from: previous.from, to: proposed) else {
            return proposed == previous.to
        }
        if more {
            return abs(newDelta) <= abs(previousDelta)
        }
        if previousDelta > 0 {
            return newDelta >= previousDelta
        }
        if previousDelta < 0 {
            return newDelta <= previousDelta
        }
        return proposed == previous.to
    }

    private static func previousGoal(in conversation: [ChatTuningTurn]) -> Goal? {
        guard let last = conversation.last else { return nil }
        let goal = goal(for: last.request)
        return goal == .unspecified ? nil : goal
    }

    private static func previousAcceptedChanges(in conversation: [ChatTuningTurn]) -> [(key: String, from: String, to: String)] {
        guard let last = conversation.last else { return [] }
        return last.changes.compactMap { text in
            let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            let sides = parts[1].components(separatedBy: "->")
            guard sides.count == 2 else { return nil }
            return (parts[0], sides[0], sides[1])
        }
    }

    private static func orderedDelta(from: String, to: String) -> Double? {
        if let left = Double(from), let right = Double(to) {
            return right - left
        }
        if let left = qualityRank(from), let right = qualityRank(to) {
            return Double(right - left)
        }
        let left = booleanRank(from)
        let right = booleanRank(to)
        if let left, let right {
            return Double(right - left)
        }
        return nil
    }

    private static func qualityRank(_ value: String) -> Int? {
        switch value.lowercased() {
        case "off", "lowest", "low", "ultralow": return 0
        case "medium", "normal", "med": return 1
        case "high": return 2
        case "veryhigh", "very high", "ultra", "ultrahigh", "very_high": return 3
        case "extreme", "cinematic", "cinematic_ultra_pc": return 4
        default: return nil
        }
    }

    private static func booleanRank(_ value: String) -> Int? {
        switch value.lowercased() {
        case "0", "false", "off", "no": return 0
        case "1", "true", "on", "yes": return 1
        default: return nil
        }
    }

    private static func splitRaw(_ raw: String) -> (key: String, value: String)? {
        guard let eq = raw.firstIndex(of: "=") else { return nil }
        let key = String(raw[..<eq])
        let value = String(raw[raw.index(after: eq)...])
        guard !key.isEmpty else { return nil }
        return (key, value)
    }
}
