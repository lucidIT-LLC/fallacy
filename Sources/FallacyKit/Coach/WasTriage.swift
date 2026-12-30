import Foundation
import FoundationModels

public enum WasTriageBackend: String, Codable, Sendable, Equatable {
    case appleFoundationModels = "Apple Intelligence (On-Device)"
}

public struct WasTriageMessage: Identifiable, Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable, Equatable {
        case user
        case was
        /// User-visible generation failure. Not a generated Was description.
        case notice
    }

    public let id: UUID
    public let role: Role
    public let text: String
    public let backend: WasTriageBackend?
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        backend: WasTriageBackend? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.backend = backend
        self.timestamp = timestamp
    }
}

public struct WasTriageReply: Sendable, Equatable {
    public let text: String
    public let backend: WasTriageBackend

    public init(text: String, backend: WasTriageBackend) {
        self.text = text
        self.backend = backend
    }
}

public enum WasTriageError: Error, LocalizedError, Sendable, Equatable {
    case unavailable
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            "Apple Intelligence is not available."
        case .emptyResponse:
            "Apple Intelligence returned an empty description."
        }
    }
}

/// Conversation copy for Was descriptions. Failures stay visible; they are not generated descriptions.
public enum WasTriageConversationCopy {
    public static func generationFailureNotice(for _: Error) -> String {
        "Apple Intelligence could not generate a description. Ask again to retry."
    }
}

/// Honest availability for Apple's on-device FoundationModels (`SystemLanguageModel.default`).
public enum WasAppleIntelligenceStatus: Sendable, Equatable {
    case available
    case notEnabled
    case deviceNotEligible
    case modelNotReady
    case other

    public var isAvailable: Bool {
        self == .available
    }

    public var chipLabel: String {
        switch self {
        case .available:
            "Apple Intelligence Ready"
        case .notEnabled:
            "Apple Intelligence Off"
        case .deviceNotEligible:
            "Apple Intelligence Unavailable"
        case .modelNotReady:
            "Apple Intelligence Not Ready"
        case .other:
            "Apple Intelligence Unavailable"
        }
    }
}

/// Availability probe for Apple's on-device FoundationModels (`SystemLanguageModel.default`).
public enum WasOnDeviceModel {
    public static var isAvailable: Bool {
        status == .available
    }

    public static var status: WasAppleIntelligenceStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                return .notEnabled
            case .deviceNotEligible:
                return .deviceNotEligible
            case .modelNotReady:
                return .modelNotReady
            @unknown default:
                return .other
            }
        @unknown default:
            return .other
        }
    }

    public static var statusSummary: String {
        status.chipLabel
    }
}

/// Concise, evidence-first Apple Silicon / Metal / game-tuning descriptions from on-device Apple Intelligence.
/// When Apple Intelligence is off or unavailable, this engine produces no generated descriptions.
public struct WasTriageEngine: Sendable {
    public static let personaInstructions = """
    You are Was, o-MATIC's Apple platform and Metal game-tuning engineer inside Fallacy™.
    Be concise, direct, and strictly evidence-first. Never guess hardware numbers or invent CVars.
    Ground every answer in the measured Apple Silicon SoC, live IOKit EDID luminance/VRR/HDR10 telemetry,
    OS28 Zero-Rosetta Mach-O results, and Fallacy's curated profile guardrails:
    - RDR2: anisotropicFiltering is strictly 0..4 (4=16x), dlssIndex=0 MUST pair with dlssQuality=5, ssdoResolution stays Low/Medium, msaa=0 avoids ~42% D3DMetal cliff.
    - KCD I: CryEngine 3 wraps 64 GB VRAM mod 4096 MB; fix via init-time user.cfg r_TexturesStreamPoolSize=6144; skip WINEMSYNC on Hadron inproc_sync.
    - DualSense Bluetooth in Wine/CrossOver: Services\\winebus Enable SDL=1, Map Controllers=1, DisableHidraw=1.
    - Bundle surgery (libtcp_noopt.dylib, libgnutls.30.dylib, ARM64EC Wine migration, codesign --verify) stays outside this app. Export a read-only HOSS packet instead of inventing a write path.
    Keep answers under 5 crisp sentences or bullet points.
    """

    public init() {}

    public func diagnose(
        question: String,
        snapshot: HardwareSnapshot,
        activeProfile: GameTuningProfile?
    ) async throws -> WasTriageReply {
        guard WasOnDeviceModel.isAvailable else {
            throw WasTriageError.unavailable
        }

        let context = Self.buildGroundedContext(snapshot: snapshot, activeProfile: activeProfile)
        let prompt = """
        LIVE RIG CONTEXT:
        \(context)

        USER QUESTION:
        \(question)
        """

        let session = LanguageModelSession(instructions: Self.personaInstructions)
        let response = try await session.respond(to: prompt)
        let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw WasTriageError.emptyResponse
        }
        return WasTriageReply(text: text, backend: .appleFoundationModels)
    }

    public static func buildGroundedContext(snapshot: HardwareSnapshot, activeProfile: GameTuningProfile?) -> String {
        var lines: [String] = []
        let s = snapshot.silicon
        lines.append("Silicon: \(s.chipName) (\(s.machineModel)), \(s.coreTopologyLabel), \(s.unifiedMemoryGB) GB unified RAM, \(s.metalTier), MetalFX=\(s.supportsMetalFX)")
        let machine = snapshot.machineState
        lines.append("Machine state: thermal \(machine.thermalState), lowPower=\(machine.isLowPowerModeEnabled), power=\(machine.powerSource), headroom=\(machine.headroom.rawValue)")
        switch machine.headroom {
        case .ample:
            lines.append("This Mac can take higher settings. A better-looking goal may open quality further. A smoother goal should still cut real load.")
        case .constrained:
            lines.append("This Mac needs lighter settings. A smoother goal should back expensive options off further. A better-looking goal should stay modest.")
        case .balanced:
            lines.append("This Mac is in a middle band. Prefer one safe step.")
        }
        if let d = snapshot.primaryDisplay {
            let nits = d.edidMaxLuminanceNits.map { String(format: "%.1f nits peak", $0) } ?? "EDR fallback"
            let avg = d.edidMaxFrameAverageNits.map { String(format: "%.1f nits avg", $0) } ?? "N/A"
            let target = d.recommendedGameHDRPeakNits.map { "\($0) nits" } ?? "SDR"
            lines.append("Display: \(d.name) \(d.resolutionLabel) @ \(d.refreshRateInt) Hz, VRR=\(d.vrrRangeLabel ?? "Fixed"), \(d.hdrFormatLabel), EDID=\(nits) / \(avg), Recommended Game HDR=\(target), HDR10+=\(d.supportsHDR10Plus)")
        }
        if snapshot.controllers.isEmpty {
            lines.append("Controllers: None attached")
        } else {
            let desc = snapshot.controllers.map { "\($0.name) (\($0.vidPidLabel ?? $0.transport), needsWinebus=\($0.needsWinebusXInputFix))" }
            lines.append("Controllers: \(desc.joined(separator: "; "))")
        }
        lines.append("OS28 Fleet: scanned=\(snapshot.os28Summary.scannedBundles), ready=\(snapshot.os28Summary.os28ReadyCount), rosettaBlocked=\(snapshot.os28Summary.rosettaBlockedCount)")
        if let profile = activeProfile {
            let validation = ProfileValidator.validate(profile, unifiedMemoryGB: s.unifiedMemoryGB)
            lines.append("Active Profile: \(profile.title) (\(profile.configFileName), \(profile.runtimeKind.rawValue)), stagedDiffs=\(profile.modifiedKnobs.count), valid=\(validation.isValid)")
        }
        return lines.joined(separator: "\n")
    }
}
