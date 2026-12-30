import Foundation

public struct GameSettingsChange: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    public let key: String
    public let fromValue: String
    public let toValue: String
    public let plainLanguage: String

    public init(key: String, fromValue: String, toValue: String, plainLanguage: String) {
        self.key = key
        self.fromValue = fromValue
        self.toValue = toValue
        self.plainLanguage = plainLanguage
    }
}

public struct GameSettingsValidationReport: Codable, Sendable, Equatable {
    public let accepted: [GameSettingsChange]
    public let rejected: [ProfileValidationIssue]
    public let warnings: [ProfileValidationIssue]

    public var isValid: Bool { rejected.isEmpty && !accepted.isEmpty }

    public init(accepted: [GameSettingsChange], rejected: [ProfileValidationIssue], warnings: [ProfileValidationIssue]) {
        self.accepted = accepted
        self.rejected = rejected
        self.warnings = warnings
    }
}

/// Code-side validation for any-game proposals: existing keys, matching types, and sane ranges.
public enum GameSettingsValidator {
    public static func validate(
        document: GameSettingsDocument,
        updates: [String: String],
        profile: GameTuningProfile? = nil,
        unifiedMemoryGB: Int = 64
    ) -> GameSettingsValidationReport {
        var accepted: [GameSettingsChange] = []
        var rejected: [ProfileValidationIssue] = []
        var warnings: [ProfileValidationIssue] = []

        guard document.isReadable else {
            rejected.append(ProfileValidationIssue(
                severity: .error,
                code: "UNREADABLE_SETTINGS",
                message: document.unavailableReason ?? "These settings are not readable text."
            ))
            return GameSettingsValidationReport(accepted: [], rejected: rejected, warnings: [])
        }

        let byKey = Dictionary(document.entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        for key in updates.keys.sorted() {
            guard let proposed = updates[key] else { continue }
            guard let current = resolveEntry(key, in: byKey) else {
                rejected.append(ProfileValidationIssue(
                    severity: .error,
                    code: "UNKNOWN_KEY",
                    knobID: key,
                    message: "\(key) is not in this settings file. Fallacy leaves unrecognized settings alone."
                ))
                continue
            }
            if proposed == current.value || proposed.caseInsensitiveCompare(current.value) == .orderedSame {
                continue
            }
            if current.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rejected.append(ProfileValidationIssue(
                    severity: .error,
                    code: "EMPTY_CURRENT",
                    knobID: current.key,
                    message: "\(current.key) has no current value. Fallacy leaves it alone."
                ))
                continue
            }
            if let issue = typeIssue(key: current.key, current: current, proposed: proposed) {
                rejected.append(issue)
                continue
            }
            if let issue = rangeIssue(key: current.key, current: current, proposed: proposed) {
                rejected.append(issue)
                continue
            }
            if let issue = choiceIssue(key: current.key, current: current, proposed: proposed) {
                rejected.append(issue)
                continue
            }
            accepted.append(GameSettingsChange(
                key: current.key,
                fromValue: current.value,
                toValue: proposed,
                plainLanguage: plainLanguage(for: current, proposed: proposed)
            ))
        }

        if let profile {
            let profileIssues = curatedIssues(
                profile: profile,
                document: document,
                updates: Dictionary(accepted.map { ($0.key, $0.toValue) }, uniquingKeysWith: { first, _ in first }),
                unifiedMemoryGB: unifiedMemoryGB
            )
            rejected.append(contentsOf: profileIssues.filter { $0.severity == .error })
            warnings.append(contentsOf: profileIssues.filter { $0.severity == .warning })
            if !profileIssues.filter({ $0.severity == .error }).isEmpty {
                let blocked = Set(profileIssues.filter { $0.severity == .error }.compactMap(\.knobID))
                accepted.removeAll { change in
                    blocked.contains(change.key) || profile.knobs.contains(where: { $0.configKey == change.key && blocked.contains($0.id) })
                }
            }
        }

        return GameSettingsValidationReport(accepted: accepted, rejected: rejected, warnings: warnings)
    }

    public static func curatedGuidance(for profile: GameTuningProfile) -> String {
        var lines = ["Curated profile guidance for \(profile.title):"]
        for knob in profile.knobs {
            let options = knob.options.joined(separator: ", ")
            let guardNote = knob.guardNote.map { " Guard: \($0)" } ?? ""
            lines.append("- \(knob.configKey) (\(knob.title)): current \(knob.currentValue); allowed \(options). \(knob.why)\(guardNote)")
        }
        switch profile.id {
        case "rdr2":
            lines.append("RDR2: anisotropicFiltering is 0..4 (4 = 16x). dlssIndex=0 must pair with dlssQuality=5. Keep ssdoResolution Low or Medium.")
        case "kcd1":
            lines.append("KCD I: keep init-time r_TexturesStreamPoolSize. Do not invent CVars.")
        case "bg3-mac":
            lines.append("BG3: HDRMaxLuminance stays between 100 and 4000.")
        case "cyberpunk-mac":
            lines.append("Cyberpunk 2077: MaxLuminance stays between 100 and 4000.")
        case "nms-mac":
            lines.append("No Man's Sky: FoVOnFoot stays between 60 and 130.")
        default:
            break
        }
        return lines.joined(separator: "\n")
    }

    private static func resolveEntry(_ key: String, in byKey: [String: GameSettingsEntry]) -> GameSettingsEntry? {
        if let exact = byKey[key] { return exact }
        if let suffix = byKey.values.first(where: { $0.key.hasSuffix(".\(key)") || $0.key.hasSuffix("|\(key)") }) {
            return suffix
        }
        return nil
    }

    private static func typeIssue(key: String, current: GameSettingsEntry, proposed: String) -> ProfileValidationIssue? {
        let proposedKind = GameSettingsCodec.kind(of: proposed)
        switch current.kind {
        case .boolean:
            let allowed = booleanTokens(matching: current.value)
            if allowed.contains(proposed.lowercased()) { return nil }
            return ProfileValidationIssue(
                severity: .error,
                code: "TYPE_MISMATCH",
                knobID: key,
                message: "\(key) is a yes/no setting. '\(proposed)' is not a matching value."
            )
        case .integer:
            if Int(proposed) != nil { return nil }
            return ProfileValidationIssue(
                severity: .error,
                code: "TYPE_MISMATCH",
                knobID: key,
                message: "\(key) is a whole number. '\(proposed)' is not."
            )
        case .decimal:
            if Double(proposed) != nil { return nil }
            return ProfileValidationIssue(
                severity: .error,
                code: "TYPE_MISMATCH",
                knobID: key,
                message: "\(key) is a number. '\(proposed)' is not."
            )
        case .text:
            if proposed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ProfileValidationIssue(
                    severity: .error,
                    code: "EMPTY_VALUE",
                    knobID: key,
                    message: "\(key) cannot be empty."
                )
            }
            if proposed.count > 120 {
                return ProfileValidationIssue(
                    severity: .error,
                    code: "VALUE_TOO_LONG",
                    knobID: key,
                    message: "\(key) value is too long."
                )
            }
            _ = proposedKind
            return nil
        }
    }

    private static func rangeIssue(key: String, current: GameSettingsEntry, proposed: String) -> ProfileValidationIssue? {
        if let hinted = hintedRange(from: current.commentHint), let number = Double(proposed) {
            if number < hinted.min || number > hinted.max {
                return ProfileValidationIssue(
                    severity: .error,
                    code: "RANGE_HINT",
                    knobID: key,
                    message: "\(key) should stay between \(trim(hinted.min)) and \(trim(hinted.max))."
                )
            }
        }

        let lowered = key.lowercased()
        if let number = Double(proposed) {
            if lowered.contains("fov") || lowered.contains("fieldofview") {
                if number < 40 || number > 140 {
                    return ProfileValidationIssue(severity: .error, code: "FOV_RANGE", knobID: key, message: "\(key) field of view should stay between 40 and 140.")
                }
            }
            if lowered.contains("nit") || lowered.contains("luminance") || lowered.contains("hdrpeak") || lowered.contains("hdrmax") {
                if number < 50 || number > 4000 {
                    return ProfileValidationIssue(severity: .error, code: "HDR_RANGE", knobID: key, message: "\(key) brightness should stay between 50 and 4000.")
                }
            }
            if lowered.contains(" refreshrate") || lowered.hasSuffix("refreshrate") || lowered.contains("refresh") && !lowered.contains("numerator") {
                if number < 24 || number > 500 {
                    return ProfileValidationIssue(severity: .error, code: "REFRESH_RANGE", knobID: key, message: "\(key) refresh rate should stay between 24 and 500.")
                }
            }
            if lowered.contains("msaa") || lowered.contains("antialias") {
                if number < 0 || number > 16 {
                    return ProfileValidationIssue(severity: .error, code: "MSAA_RANGE", knobID: key, message: "\(key) anti-aliasing should stay between 0 and 16.")
                }
            }
            if lowered.contains("width") || lowered.contains("height") {
                if number < 640 && lowered.contains("width") || number < 480 && lowered.contains("height") || number > 16384 {
                    return ProfileValidationIssue(severity: .error, code: "RESOLUTION_RANGE", knobID: key, message: "\(key) resolution looks out of range.")
                }
            }
            if current.kind == .integer, let currentInt = Int(current.value), currentInt >= 0, currentInt <= 1, ["0", "1"].contains(current.value) {
                if let proposedInt = Int(proposed), proposedInt < 0 || proposedInt > 1, current.commentHint?.contains("0 or 1") == true {
                    return ProfileValidationIssue(severity: .error, code: "BOOL_INT_RANGE", knobID: key, message: "\(key) should stay 0 or 1.")
                }
            }
        }
        return nil
    }

    private static func choiceIssue(key: String, current: GameSettingsEntry, proposed: String) -> ProfileValidationIssue? {
        guard let choices = hintedChoices(from: current.commentHint), !choices.isEmpty else { return nil }
        if choices.contains(where: { $0.caseInsensitiveCompare(proposed) == .orderedSame }) {
            return nil
        }
        return ProfileValidationIssue(
            severity: .error,
            code: "ENUM_HINT",
            knobID: key,
            message: "\(key) should stay one of: \(choices.joined(separator: ", "))."
        )
    }

    private static func hintedChoices(from comment: String?) -> [String]? {
        guard var comment else { return nil }
        if let marker = comment.range(of: "//", options: .backwards) {
            comment = String(comment[marker.upperBound...])
        }
        comment = comment.trimmingCharacters(in: CharacterSet(charactersIn: "/#; "))
        guard comment.localizedCaseInsensitiveContains(" or ") else { return nil }
        if comment.range(of: #"\d+(?:\.\d+)?\s*(?:to|-)\s*\d+"#, options: .regularExpression) != nil {
            return nil
        }
        let parts = comment.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(?:or)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        guard parts.count >= 2 else { return nil }
        if parts.contains(where: { $0.contains(" to ") || $0.count > 40 }) { return nil }
        return parts
    }

    private static func curatedIssues(
        profile: GameTuningProfile,
        document: GameSettingsDocument,
        updates: [String: String],
        unifiedMemoryGB: Int
    ) -> [ProfileValidationIssue] {
        var issues: [ProfileValidationIssue] = []
        var staged = profile
        for (key, value) in updates {
            if let idx = staged.knobs.firstIndex(where: { $0.configKey == key || $0.id == key }) {
                staged.knobs[idx].currentValue = value
            }
        }
        issues.append(contentsOf: ProfileValidator.validate(staged, unifiedMemoryGB: unifiedMemoryGB).issues)

        switch profile.id {
        case "rdr2":
            var merged = updates
            if updates["dlssIndex"] != nil || updates["dlssQuality"] != nil {
                if merged["dlssIndex"] == nil { merged["dlssIndex"] = document.valuesByKey["dlssIndex"] }
                if merged["dlssQuality"] == nil { merged["dlssQuality"] = document.valuesByKey["dlssQuality"] }
            }
            issues.append(contentsOf: ProfileValidator.validateRDR2Updates(merged))
        case "kcd1":
            if updates["r_TexturesStreamPoolSize"] != nil {
                issues.append(contentsOf: ProfileValidator.validateKCDUpdates(
                    ["r_TexturesStreamPoolSize": updates["r_TexturesStreamPoolSize"] ?? ""],
                    unifiedMemoryGB: unifiedMemoryGB
                ).filter { $0.code != "KCD_MISSING_INIT_STREAM_POOL" || updates["r_TexturesStreamPoolSize"] == nil })
            }
        case "bg3-mac":
            if let lum = Double(updates["HDRMaxLuminance"] ?? ""), !(100...4000).contains(lum) {
                issues.append(ProfileValidationIssue(severity: .error, code: "BG3_HDR_BOUNDS", knobID: "bg3.hdrPeak", message: "BG3 HDRMaxLuminance must be between 100 and 4000 nits."))
            }
        case "cyberpunk-mac":
            if let lum = Double(updates["MaxLuminance"] ?? ""), !(100...4000).contains(lum) {
                issues.append(ProfileValidationIssue(severity: .error, code: "CP_HDR_BOUNDS", knobID: "cp.hdrMax", message: "Cyberpunk 2077 MaxLuminance must be between 100 and 4000 nits."))
            }
        case "nms-mac":
            if let fov = Double(updates["FoVOnFoot"] ?? ""), !(60...130).contains(fov) {
                issues.append(ProfileValidationIssue(severity: .error, code: "NMS_FOV_BOUNDS", knobID: "nms.fov", message: "No Man's Sky FoVOnFoot must stay between 60 and 130."))
            }
        default:
            break
        }
        return issues
    }

    private static func booleanTokens(matching current: String) -> Set<String> {
        switch current.lowercased() {
        case "true", "false":
            return ["true", "false"]
        case "yes", "no":
            return ["yes", "no"]
        case "on", "off":
            return ["on", "off"]
        case "0", "1":
            return ["0", "1"]
        default:
            return ["true", "false", "0", "1", "yes", "no", "on", "off"]
        }
    }

    private static func hintedRange(from comment: String?) -> (min: Double, max: Double)? {
        guard let comment else { return nil }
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

    private static func plainLanguage(for entry: GameSettingsEntry, proposed: String) -> String {
        "Change \(friendlyName(entry.key)) from \(entry.value) to \(proposed)."
    }

    public static func friendlyName(_ key: String) -> String {
        let bare = key.split(separator: "|").last.map(String.init) ?? key
        let last = bare.split(separator: ".").last.map(String.init) ?? bare
        var spaced = ""
        var previous: Character?
        for char in last {
            if char.isUppercase, let previous, previous.isLowercase || previous.isNumber {
                spaced.append(" ")
            }
            spaced.append(char)
            previous = char
        }
        return spaced.replacingOccurrences(of: "_", with: " ")
    }

    private static func trim(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(value)
    }
}
