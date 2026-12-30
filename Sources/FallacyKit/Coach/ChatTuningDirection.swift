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
            "ssao", "motionblur", "motion_blur", "blur", "water", "reflectentit", "texture",
            "dxr", "volumetric",
        ]
        if heavy.contains(where: { key.contains($0) }) {
            return .higherLooksBetter
        }
        if qualityRank(entry.value) != nil {
            return .higherLooksBetter
        }
        if booleanRank(entry.value) != nil {
            let toggles = ["blur", "shadow", "hdr", "water", "ssao", "aa", "msaa", "dxr", "reflect", "occlusion", "volumetric"]
            if toggles.contains(where: { key.contains($0) }) {
                return key.contains("disable") ? .lowerLooksBetter : .higherLooksBetter
            }
        }
        return .unknown
    }

    /// When the model leaves nothing usable, offer a small change that matches the request.
    public static func recoveredUpdates(
        document: GameSettingsDocument,
        request: String,
        conversation: [ChatTuningTurn],
        preferredKeys: [String] = [],
        headroom: MachineHeadroom = .balanced
    ) -> [String: String] {
        let goal = goal(for: request, conversation: conversation)
        switch goal {
        case .unspecified:
            return [:]
        case .followUpLess:
            return easedPreviousUpdates(document: document, conversation: conversation)
        case .followUpMore:
            return furtherPreviousUpdates(document: document, conversation: conversation)
        case .lookBetter, .runSmoother:
            return goalUpdates(
                document: document,
                improveLooks: goal == .lookBetter,
                preferredKeys: preferredKeys,
                largerStep: usesLargerStep(goal: goal, headroom: headroom)
            )
        }
    }

    public static func usesLargerStep(goal: Goal, headroom: MachineHeadroom) -> Bool {
        switch (goal, headroom) {
        case (.lookBetter, .ample), (.runSmoother, .constrained), (.runSmoother, .ample):
            return true
        case (.lookBetter, .constrained), (.lookBetter, .balanced), (.runSmoother, .balanced),
             (.followUpLess, _), (.followUpMore, _), (.unspecified, _):
            return false
        }
    }

    public static func capabilityAdjustedValue(
        entry: GameSettingsEntry,
        proposed: String,
        request: String,
        conversation: [ChatTuningTurn],
        snapshot: HardwareSnapshot
    ) -> String {
        let goal = goal(for: request, conversation: conversation)
        let headroom = snapshot.machineState.headroom
        if goal == .lookBetter, headroom == .ample {
            return widenedValue(entry: entry, proposed: proposed, improveLooks: true)
        }
        if goal == .runSmoother, headroom == .constrained {
            return widenedValue(entry: entry, proposed: proposed, improveLooks: false)
        }
        if goal == .lookBetter, headroom == .ample, let display = snapshot.primaryDisplay {
            let key = entry.key.lowercased()
            if key.contains("fps"), let current = Int(entry.value), let proposedFPS = Int(proposed) {
                let refresh = display.refreshRateInt
                if current > 0, current < refresh, proposedFPS <= current {
                    return String(refresh)
                }
            }
        }
        return proposed
    }

    private static func widenedValue(entry: GameSettingsEntry, proposed: String, improveLooks: Bool) -> String {
        guard let current = Int(entry.value), let next = Int(proposed) else { return proposed }
        let delta = next - current
        guard abs(delta) == 1 else { return proposed }
        let further = current + (delta > 0 ? 2 : -2)
        guard let range = hintedRange(entry) else { return proposed }
        if Double(further) < range.min || Double(further) > range.max { return proposed }
        let candidate = String(further)
        if rejection(entry: entry, proposed: candidate, request: improveLooks ? "make it look better" : "make this run smoother", conversation: []) != nil {
            return proposed
        }
        return candidate
    }

    public static func canStillMove(
        document: GameSettingsDocument,
        request: String,
        conversation: [ChatTuningTurn]
    ) -> Bool {
        !recoveredUpdates(document: document, request: request, conversation: conversation).isEmpty
    }

    public static func retryNote(rejected: [ProfileValidationIssue], request: String) -> String {
        var lines = [
            "The previous proposal was rejected because it went the wrong way for this request.",
            "PLAYER REQUEST: \(request)",
            "Propose a different change that matches that request.",
        ]
        for issue in rejected.prefix(8) {
            lines.append("- \(issue.message)")
        }
        lines.append("Do not repeat a rejected value. Leave already-current values alone.")
        return lines.joined(separator: "\n")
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
            if turnsVSyncOff(entry: entry, proposed: proposed) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) would turn vsync off. That is not a smoother change Fallacy will offer.")
            }
        case .followUpLess:
            if conversation.last != nil, previousAcceptedChanges(in: conversation).isEmpty {
                return issue(entry: entry, proposed: proposed, message: "There is no previous change to reduce. Fallacy left \(entry.key) alone.")
            }
            if !previousAcceptedChanges(in: conversation).isEmpty,
               !previousAcceptedChanges(in: conversation).contains(where: { $0.key == entry.key || entry.key.hasSuffix(".\($0.key)") || $0.key.hasSuffix(".\(entry.key)") }) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) was not part of the previous proposal. A bit less has to reduce that proposal.")
            }
            if repeatsOrExceedsPrevious(entry: entry, proposed: proposed, conversation: conversation, more: false) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) repeats or goes past the previous proposal. A bit less has to reduce that proposal.")
            }
            if goesPastPreviousTarget(entry: entry, proposed: proposed, conversation: conversation, more: false) {
                return issue(entry: entry, proposed: proposed, message: "\(entry.key) goes further than the previous proposal. A bit less has to reduce that proposal.")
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
        rejected: [ProfileValidationIssue],
        recovered: Bool = false
    ) -> String {
        let goal = goal(for: request, conversation: conversation)
        guard goal != .unspecified else { return modelSummary }
        if !accepted.isEmpty {
            if recovered {
                let listed = accepted.map { "\($0.key) from \($0.fromValue) to \($0.toValue)" }.joined(separator: "; ")
                if goal == .followUpLess {
                    return "A bit less eases the previous proposal: \(listed)."
                }
                if rejected.contains(where: { $0.code == "GOAL_DIRECTION" || $0.code == "FOLLOW_UP_DIRECTION" }) {
                    return "The first proposal went the wrong way, so Fallacy suggested a change that matches the request: \(listed)."
                }
                return "Fallacy suggested a change that matches the request: \(listed)."
            }
            return modelSummary
        }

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
            if canStillMove(document: document, request: request, conversation: conversation) {
                return "Those settings are already at that end."
            }
            return "Those settings are already at that end. Nothing useful can change."
        }
        if rejected.contains(where: { $0.code == "GOAL_DIRECTION" || $0.code == "FOLLOW_UP_DIRECTION" }) {
            return "The proposed changes went the wrong way for that request. Nothing useful can change from the settings Fallacy can see."
        }
        return "Nothing useful can change for that request with the settings Fallacy can see."
    }

    private static func goalUpdates(
        document: GameSettingsDocument,
        improveLooks: Bool,
        preferredKeys: [String],
        largerStep: Bool
    ) -> [String: String] {
        let preferred = Set(preferredKeys.map { $0.lowercased() })
        let ranked = recoverableEntries(document).compactMap { entry -> (GameSettingsEntry, String, Int)? in
            guard let stepped = steppedValue(entry: entry, improveLooks: improveLooks, largerStep: largerStep) else {
                return nil
            }
            var score = 0
            if preferred.contains(entry.key.lowercased()) || preferred.contains(where: { entry.key.lowercased().hasSuffix(".\($0)") }) {
                score += 20
            }
            let haystack = entry.key.lowercased()
            if ["msaa", "shadow", "hdr", "water", "texture", "mesh", "quality", "blur"].contains(where: { haystack.contains($0) }) {
                score += 8
            }
            if haystack.contains("texturequality") || haystack.contains("meshquality") {
                score += 16
            }
            if let from = Int(entry.value), let to = Int(stepped), abs(to - from) >= 2 {
                score += 12
            }
            return (entry, stepped, score)
        }
        .sorted { lhs, rhs in
            if lhs.2 != rhs.2 { return lhs.2 > rhs.2 }
            return lhs.0.key < rhs.0.key
        }

        var updates: [String: String] = [:]
        for item in ranked.prefix(3) {
            updates[item.0.key] = item.1
        }
        return updates
    }

    private static func easedPreviousUpdates(
        document: GameSettingsDocument,
        conversation: [ChatTuningTurn]
    ) -> [String: String] {
        var updates: [String: String] = [:]
        let byKey = Dictionary(document.entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let previous = previousAcceptedChanges(in: conversation)
        for change in previous {
            guard let entry = resolve(change.key, in: byKey),
                  let eased = easedValue(from: change.from, to: change.to, current: entry.value),
                  eased != entry.value else { continue }
            updates[entry.key] = eased
        }
        if updates.isEmpty, previous.count > 1, let first = previous.first,
           let entry = resolve(first.key, in: byKey), first.to != entry.value {
            updates[entry.key] = first.to
        }
        return updates
    }

    private static func furtherPreviousUpdates(
        document: GameSettingsDocument,
        conversation: [ChatTuningTurn]
    ) -> [String: String] {
        var updates: [String: String] = [:]
        let byKey = Dictionary(document.entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for previous in previousAcceptedChanges(in: conversation) {
            guard let entry = resolve(previous.key, in: byKey) else { continue }
            let improveLooks = previousGoal(in: conversation) == .lookBetter
            guard let stepped = steppedValue(entry: GameSettingsEntry(key: entry.key, value: previous.to, kind: entry.kind, commentHint: entry.commentHint), improveLooks: improveLooks, largerStep: false),
                  stepped != entry.value else { continue }
            updates[entry.key] = stepped
        }
        return updates
    }

    private static func recoverableEntries(_ document: GameSettingsDocument) -> [GameSettingsEntry] {
        let keys = document.entries.map(\.key)
        return document.entries.filter { entry in
            if entry.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            if document.format == .ini, entry.key.contains(".") { return false }
            if keys.contains(where: { $0 != entry.key && ($0.hasSuffix(".\(entry.key)") || $0.hasSuffix("|\(entry.key)")) }) {
                return false
            }
            let key = entry.key.lowercased()
            let skip = [
                "width", "height", "gamma", "brightness", "contrast", "fov", "volume",
                "mouse", "sensitiv", "vendor", "device", "dxlevel", "window", "monitor",
                "refresh", "nits", "luminance", "vsync", "fps",
            ]
            if skip.contains(where: { key.contains($0) }) { return false }
            if key.contains("size") { return false }
            if ["seen", "shown", "calibration", "optionseen"].contains(where: { key.contains($0) }) { return false }
            return qualitySense(for: entry) != .unknown
        }
    }

    private static func steppedValue(entry: GameSettingsEntry, improveLooks: Bool, largerStep: Bool) -> String? {
        let sense = qualitySense(for: entry)
        guard sense != .unknown else { return nil }
        let raiseNumber: Bool
        switch (sense, improveLooks) {
        case (.higherLooksBetter, true), (.lowerLooksBetter, false):
            raiseNumber = true
        case (.higherLooksBetter, false), (.lowerLooksBetter, true):
            raiseNumber = false
        case (.unknown, _):
            return nil
        }

        if let current = Int(entry.value) {
            let rangeMax = hintedMax(entry)
            if (current == 0 || current == 1), rangeMax == nil || rangeMax ?? 1 <= 1 {
                let nextBool = raiseNumber ? 1 : 0
                if nextBool == current { return nil }
                return String(nextBool)
            }
            let span = largerStep && (rangeMax ?? 0) >= 2 ? 2 : 1
            let signed = raiseNumber ? span : -span
            var next = current + signed
            if let range = hintedRange(entry) {
                next = min(max(next, Int(range.min)), Int(range.max))
            } else if next < 0, current >= 0 {
                return nil
            }
            if next == current { return nil }
            return String(next)
        }

        if let currentRank = qualityRank(entry.value) {
            if improveLooks {
                let currentWord = entry.value.lowercased()
                if currentWord.contains("ultra") || currentWord.contains("cinematic") || currentWord.contains("extreme") {
                    return nil
                }
            }
            let nextRank = raiseNumber ? currentRank + 1 : currentRank - 1
            guard let word = qualityWord(rank: nextRank, current: entry.value) else { return nil }
            if word.caseInsensitiveCompare(entry.value) == .orderedSame { return nil }
            return word
        }

        if let currentBool = booleanRank(entry.value) {
            let nextBool = raiseNumber ? 1 : 0
            if nextBool == currentBool { return nil }
            return booleanToken(nextBool, matching: entry.value)
        }
        return nil
    }

    public static func expandedSmootherValue(entry: GameSettingsEntry, proposed: String) -> String {
        guard qualitySense(for: entry) == .lowerLooksBetter,
              let current = Int(entry.value),
              let next = Int(proposed),
              current == 0,
              next == 1,
              (hintedMax(entry) ?? 0) >= 2 else {
            return proposed
        }
        return "2"
    }

    private static func turnsVSyncOff(entry: GameSettingsEntry, proposed: String) -> Bool {
        guard entry.key.lowercased().contains("vsync") else { return false }
        let on = ["1", "true", "on", "yes"]
        let off = ["0", "false", "off", "no"]
        return on.contains(entry.value.lowercased()) && off.contains(proposed.lowercased())
    }

    private static func easedValue(from: String, to: String, current: String) -> String? {
        if let start = Int(from), let end = Int(to), abs(end - start) >= 2 {
            let eased = start + (end - start) / 2
            if eased == start || eased == end { return nil }
            return String(eased)
        }
        if let start = qualityRank(from), let end = qualityRank(to), abs(end - start) >= 2 {
            let eased = start + (end - start) / 2
            return qualityWord(rank: eased, current: to)
        }
        _ = current
        return nil
    }

    private static func qualityWord(rank: Int, current: String) -> String? {
        let upper = current == current.uppercased() && current != current.lowercased()
        let word: String?
        switch rank {
        case 0: word = current.lowercased() == "off" ? "off" : "low"
        case 1: word = "medium"
        case 2: word = "high"
        case 3:
            if current.lowercased().contains("very") { word = current.lowercased().contains(" ") ? "very high" : "veryhigh" }
            else if current.lowercased().contains("ultra") { word = current.lowercased() == "ultrahigh" || current.lowercased().contains("ultra") ? (current.lowercased() == "ultrahigh" ? "ultrahigh" : "ultra") : "veryhigh" }
            else { word = "veryhigh" }
        case 4: word = current.lowercased().contains("cinematic") ? current : "extreme"
        default: word = nil
        }
        guard let word else { return nil }
        if current.lowercased() == "ultrahigh", rank == 2 { return current.first?.isUppercase == true ? "High" : "high" }
        if current.lowercased() == "veryhigh", rank == 2 { return current.first?.isUppercase == true ? "High" : "high" }
        if current.lowercased() == "veryhigh", rank == 3 { return current }
        if current.lowercased() == "veryhigh", rank == 4 { return current.first?.isUppercase == true ? "UltraHigh" : "ultrahigh" }
        if current.lowercased() == "high", rank == 3 { return current.first?.isUppercase == true ? "UltraHigh" : "ultrahigh" }
        return upper ? word.uppercased() : (current.first?.isUppercase == true ? word.capitalized : word)
    }

    private static func booleanToken(_ rank: Int, matching current: String) -> String {
        switch current.lowercased() {
        case "true", "false": return rank == 1 ? "true" : "false"
        case "on", "off": return rank == 1 ? "on" : "off"
        case "yes", "no": return rank == 1 ? "yes" : "no"
        default: return rank == 1 ? "1" : "0"
        }
    }

    private static func hintedRange(_ entry: GameSettingsEntry) -> (min: Double, max: Double)? {
        guard let comment = entry.commentHint else { return nil }
        let pattern = #"(-?\d+(?:\.\d+)?)\s*(?:to|-)\s*(-?\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(comment.startIndex..<comment.endIndex, in: comment)
        guard let match = regex.firstMatch(in: comment, range: range),
              let minRange = Range(match.range(at: 1), in: comment),
              let maxRange = Range(match.range(at: 2), in: comment),
              let min = Double(comment[minRange]),
              let max = Double(comment[maxRange]) else { return nil }
        return (min, max)
    }

    private static func hintedMax(_ entry: GameSettingsEntry) -> Int? {
        hintedRange(entry).map { Int($0.max) }
    }

    private static func resolve(_ key: String, in byKey: [String: GameSettingsEntry]) -> GameSettingsEntry? {
        if let exact = byKey[key] { return exact }
        return byKey.values.first(where: { $0.key.hasSuffix(".\(key)") || $0.key.hasSuffix("|\(key)") })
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

    private static func goesPastPreviousTarget(
        entry: GameSettingsEntry,
        proposed: String,
        conversation: [ChatTuningTurn],
        more: Bool
    ) -> Bool {
        guard let previous = previousAcceptedChanges(in: conversation).first(where: { $0.key == entry.key }) else {
            return false
        }
        guard let pastTarget = orderedDelta(from: previous.to, to: proposed),
              let previousDelta = orderedDelta(from: previous.from, to: previous.to) else {
            return false
        }
        if more { return false }
        if previousDelta > 0 { return pastTarget > 0 }
        if previousDelta < 0 { return pastTarget < 0 }
        return false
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
        let lowered = value.lowercased()
        switch lowered {
        case "off", "lowest", "low", "ultralow", "disabled", "none": return 0
        case "medium", "normal", "med": return 1
        case "high": return 2
        case "veryhigh", "very high", "ultra", "ultrahigh", "very_high": return 3
        case "extreme", "cinematic", "cinematic_ultra_pc": return 4
        default:
            if lowered.contains("ultra") || lowered.contains("cinematic") { return 4 }
            if lowered.contains("very high") || lowered.contains("veryhigh") { return 3 }
            if lowered.contains("high") { return 2 }
            if lowered.contains("medium") { return 1 }
            if lowered.contains("low") { return 0 }
            return nil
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
