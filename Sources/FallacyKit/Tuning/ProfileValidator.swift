import Foundation

public struct ProfileValidationIssue: Codable, Sendable, Equatable, Identifiable {
    public enum Severity: String, Codable, Sendable, Equatable {
        case error
        case warning
    }

    public var id: String { "\(severity.rawValue):\(code):\(knobID ?? "global")" }
    public let severity: Severity
    public let code: String
    public let knobID: String?
    public let message: String

    public init(severity: Severity, code: String, knobID: String? = nil, message: String) {
        self.severity = severity
        self.code = code
        self.knobID = knobID
        self.message = message
    }
}

public struct ProfileValidationReport: Codable, Sendable, Equatable {
    public let profileID: String
    public let issues: [ProfileValidationIssue]

    public var errors: [ProfileValidationIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [ProfileValidationIssue] { issues.filter { $0.severity == .warning } }
    public var isValid: Bool { errors.isEmpty }

    public init(profileID: String, issues: [ProfileValidationIssue]) {
        self.profileID = profileID
        self.issues = issues
    }
}

/// Portable JSON recipe exported/imported by the Tweaker Workbench.
public struct ProfileRecipe: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let profileID: String
    public let profileTitle: String
    public let presetName: String
    public let exportedAt: Date
    public let values: [String: String]

    public init(
        schemaVersion: Int = ProfileRecipe.currentSchemaVersion,
        profileID: String,
        profileTitle: String,
        presetName: String,
        exportedAt: Date = Date(),
        values: [String: String]
    ) {
        self.schemaVersion = schemaVersion
        self.profileID = profileID
        self.profileTitle = profileTitle
        self.presetName = presetName
        self.exportedAt = exportedAt
        self.values = values
    }
}

public enum ProfileRecipeError: Error, LocalizedError, Sendable {
    case mismatchedProfile(expected: String, actual: String)
    case unsupportedSchemaVersion(Int)
    case validationFailed([ProfileValidationIssue])

    public var errorDescription: String? {
        switch self {
        case .mismatchedProfile(let expected, let actual):
            "Recipe is for profile '\(actual)', not '\(expected)'."
        case .unsupportedSchemaVersion(let v):
            "Unsupported Fallacy recipe schema version \(v)."
        case .validationFailed(let issues):
            "Profile guardrails rejected this configuration: " + issues.map(\.message).joined(separator: "; ")
        }
    }
}

/// Schema + engine-invariant validator protecting every curated profile from known failure modes.
public enum ProfileValidator {
    public static func validate(_ profile: GameTuningProfile, unifiedMemoryGB: Int = 64) -> ProfileValidationReport {
        var issues: [ProfileValidationIssue] = []

        // 1. Generic enum option validation
        for knob in profile.knobs {
            if !knob.options.contains(knob.currentValue) {
                issues.append(ProfileValidationIssue(
                    severity: .error,
                    code: "ENUM_OUT_OF_BOUNDS",
                    knobID: knob.id,
                    message: "\(knob.title) value '\(knob.currentValue)' is outside allowed options (\(knob.options.joined(separator: ", ")))."
                ))
            }
        }

        // 2. Game-specific engine invariants (explicit regression guards for Dec 26 discoveries)
        let updates = profile.resolvedConfigUpdates()
        switch profile.id {
        case "rdr2":
            issues.append(contentsOf: validateRDR2Updates(updates))
        case "kcd1":
            issues.append(contentsOf: validateKCDUpdates(updates, unifiedMemoryGB: unifiedMemoryGB))
        case "bg3-mac":
            if let lum = Double(updates["HDRMaxLuminance"] ?? ""), !(100...4000).contains(lum) {
                issues.append(ProfileValidationIssue(
                    severity: .error,
                    code: "BG3_HDR_BOUNDS",
                    knobID: "bg3.hdrPeak",
                    message: "BG3 HDRMaxLuminance must be between 100 and 4000 nits."
                ))
            }
        case "cyberpunk-mac":
            if let lum = Double(updates["MaxLuminance"] ?? ""), !(100...4000).contains(lum) {
                issues.append(ProfileValidationIssue(
                    severity: .error,
                    code: "CP_HDR_BOUNDS",
                    knobID: "cp.hdrMax",
                    message: "Cyberpunk 2077 MaxLuminance must be between 100 and 4000 nits."
                ))
            }
        case "nms-mac":
            if let fov = Double(updates["FoVOnFoot"] ?? ""), !(60...130).contains(fov) {
                issues.append(ProfileValidationIssue(
                    severity: .error,
                    code: "NMS_FOV_BOUNDS",
                    knobID: "nms.fov",
                    message: "No Man's Sky FoVOnFoot must stay between 60 and 130."
                ))
            }
        default:
            break
        }

        return ProfileValidationReport(profileID: profile.id, issues: issues)
    }

    /// Direct low-level validator for raw RDR2 `system.xml` key/value updates.
    public static func validateRDR2Updates(_ updates: [String: String]) -> [ProfileValidationIssue] {
        var issues: [ProfileValidationIssue] = []

        if let afRaw = updates["anisotropicFiltering"] {
            if let afInt = Int(afRaw), (0...4).contains(afInt) {
                // OK
            } else {
                issues.append(ProfileValidationIssue(
                    severity: .error,
                    code: "RDR2_AF_ENUM",
                    knobID: "rdr2.af",
                    message: "RDR2 anisotropicFiltering must be an engine enum in 0..4 (4 = 16x), never literal '\(afRaw)'."
                ))
            }
        }

        if let dlssIdx = updates["dlssIndex"], dlssIdx == "0",
           let dlssQuality = updates["dlssQuality"], dlssQuality != "5" {
            issues.append(ProfileValidationIssue(
                severity: .error,
                code: "RDR2_DLSS_BLACK_VIEWPORT",
                knobID: "rdr2.dlss",
                message: "RDR2 invariant violated: dlssIndex=0 MUST pair with dlssQuality=5 (got \(dlssQuality)) or D3DMetal renders a black 3D viewport."
            ))
        }

        if let ssdo = updates["ssdoResolution"], ssdo == "kSettingLevel_High" {
            issues.append(ProfileValidationIssue(
                severity: .error,
                code: "RDR2_SSDO_HIGH_GUARD",
                knobID: "rdr2.ssdo",
                message: "RDR2 ssdoResolution=kSettingLevel_High causes severe AO darkening/cost spikes under D3DMetal; keep Low or Medium."
            ))
        }

        if let msaa = updates["msaa"], let msaaInt = Int(msaa), msaaInt > 0 {
            issues.append(ProfileValidationIssue(
                severity: .warning,
                code: "RDR2_MSAA_CLIFF",
                knobID: "rdr2.msaa",
                message: "RDR2 MSAA > 0 incurs a ~42% GPU frame-time cliff under D3DMetal."
            ))
        }

        return issues
    }

    /// Direct low-level validator for raw CryEngine `user.cfg` CVars.
    public static func validateKCDUpdates(_ updates: [String: String], unifiedMemoryGB: Int = 64) -> [ProfileValidationIssue] {
        var issues: [ProfileValidationIssue] = []

        guard let poolStr = updates["r_TexturesStreamPoolSize"], let poolMB = Int(poolStr) else {
            issues.append(ProfileValidationIssue(
                severity: .error,
                code: "KCD_MISSING_INIT_STREAM_POOL",
                knobID: "kcd.streamPool",
                message: "KCD user.cfg must declare init-time r_TexturesStreamPoolSize to prevent CryEngine 3 32-bit VRAM wraparound."
            ))
            return issues
        }

        if unifiedMemoryGB >= 16 && poolMB < 4096 {
            issues.append(ProfileValidationIssue(
                severity: .warning,
                code: "KCD_LOW_STREAM_POOL",
                knobID: "kcd.streamPool",
                message: "r_TexturesStreamPoolSize=\(poolMB) is low for \(unifiedMemoryGB) GB unified memory; 4096–6144 MB avoids Machine Class 2 pop-in."
            ))
        }

        return issues
    }

    /// Exports a `GameTuningProfile`'s current state to pretty-printed JSON.
    public static func exportRecipeJSON(for profile: GameTuningProfile, presetName: String) throws -> String {
        var values: [String: String] = [:]
        for knob in profile.knobs {
            values[knob.id] = knob.currentValue
        }
        let recipe = ProfileRecipe(
            profileID: profile.id,
            profileTitle: profile.title,
            presetName: presetName,
            values: values
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(recipe)
        return String(decoding: data, as: UTF8.self)
    }

    /// Imports and strictly validates a JSON recipe into a copy of the target profile.
    public static func importRecipeJSON(_ json: String, into profile: GameTuningProfile, unifiedMemoryGB: Int = 64) throws -> (profile: GameTuningProfile, recipe: ProfileRecipe) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let recipe = try decoder.decode(ProfileRecipe.self, from: Data(json.utf8))
        guard recipe.schemaVersion == ProfileRecipe.currentSchemaVersion else {
            throw ProfileRecipeError.unsupportedSchemaVersion(recipe.schemaVersion)
        }
        guard recipe.profileID == profile.id else {
            throw ProfileRecipeError.mismatchedProfile(expected: profile.id, actual: recipe.profileID)
        }

        var updated = profile
        for idx in updated.knobs.indices {
            if let incoming = recipe.values[updated.knobs[idx].id] {
                updated.knobs[idx].currentValue = incoming
            }
        }

        let report = validate(updated, unifiedMemoryGB: unifiedMemoryGB)
        guard report.isValid else {
            throw ProfileRecipeError.validationFailed(report.errors)
        }
        return (updated, recipe)
    }
}

/// Applies a validated `GameTuningProfile` to a target file with an atomic SHA-256 `BackupStore` snapshot.
public enum ProfileApplier {
    public struct ApplyResult: Sendable, Equatable {
        public let snapshot: BackupSnapshot
        public let diffLines: [DiffLine]
        public let patchedText: String
    }

    public static func preview(
        profile: GameTuningProfile,
        existingText: String
    ) throws -> (patchedText: String, diffLines: [DiffLine]) {
        let report = ProfileValidator.validate(profile)
        guard report.isValid else {
            throw ProfileRecipeError.validationFailed(report.errors)
        }
        let updates = profile.resolvedConfigUpdates()
        let patched: String
        switch profile.patchFormat {
        case .rdr2XML:
            patched = try XMLPatcher.patch(xml: existingText, updates: updates, style: .tagValueAttribute)
        case .cryEngineCFG:
            patched = try CryEngineCFGPatcher.patch(cfg: existingText, updates: updates)
        case .lsxXML:
            patched = try XMLPatcher.patch(xml: existingText, updates: updates, style: .lsxAttribute)
        case .cyberpunkJSON:
            patched = try JSONPatcher.patch(json: existingText, updates: updates)
        case .mxml:
            patched = try XMLPatcher.patch(xml: existingText, updates: updates, style: .mxmlProperty)
        }
        let diff = UnifiedDiffBuilder.diff(before: existingText, after: patched)
        return (patched, diff)
    }

    public static func apply(
        profile: GameTuningProfile,
        to targetURL: URL,
        backupStore: BackupStore,
        bookmarks: LibraryRootStore? = nil,
        reason: String? = nil
    ) throws -> ApplyResult {
        let report = ProfileValidator.validate(profile)
        guard report.isValid else {
            throw ProfileRecipeError.validationFailed(report.errors)
        }

        let work: () throws -> ApplyResult = {
            let existing = (try? String(contentsOf: targetURL, encoding: .utf8)) ?? ""
            let (patched, diff) = try preview(profile: profile, existingText: existing)
            let snap = try backupStore.createSnapshot(
                gameID: profile.id,
                gameTitle: profile.title,
                files: [targetURL],
                reason: reason ?? "Apply \(profile.title) tuned profile"
            )
            let parent = targetURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            try patched.write(to: targetURL, atomically: true, encoding: .utf8)
            return ApplyResult(snapshot: snap, diffLines: diff, patchedText: patched)
        }

        if let bookmarks {
            return try bookmarks.withAccessSync(targetURL, work)
        }
        return try work()
    }
}
