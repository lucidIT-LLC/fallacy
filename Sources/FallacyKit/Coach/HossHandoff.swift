import Foundation

// MARK: - Out-of-MAS Power CLI Boundary & Was HOSS Diagnostic Packet

public struct PowerCLIBoundaryRule: Codable, Sendable, Equatable, Identifiable {
    public var id: String { capability }
    public let capability: String
    public let owner: String
    public let reason: String

    public init(capability: String, owner: String, reason: String) {
        self.capability = capability
        self.owner = owner
        self.reason = reason
    }
}

/// Defines what Fallacy.app does today versus later deep-fix work that is not in this app.
public enum PowerCLIBoundarySpec {
    public static let masBinaryName = "Fallacy.app"
    public static let powerCLIName = "later fallacy-cli (not shipped)"

    public static let rules: [PowerCLIBoundaryRule] = [
        PowerCLIBoundaryRule(
            capability: "Live Hardware, IOKit EDID, HID & Pure-Swift Mach-O OS28 Audit",
            owner: "Fallacy.app",
            reason: "Read-only Metal/sysctl/IOKit/FileHandle APIs — zero subprocesses."
        ),
        PowerCLIBoundaryRule(
            capability: "Typed Config & Wine system.reg Patching + SHA-256 Rollback",
            owner: "Fallacy.app",
            reason: "Writes game configs inside default and extra library folders, with atomic BackupStore snapshots."
        ),
        PowerCLIBoundaryRule(
            capability: "12-Tool Single-Binary `--mcp` Stdio Server",
            owner: "Fallacy.app",
            reason: "Typed JSON-RPC 2.0 tools; zero raw shell execution."
        ),
        PowerCLIBoundaryRule(
            capability: "ARM64EC + FEX Wine Runtime Migration & Bundle Re-Packaging",
            owner: "later CLI",
            reason: "Modifies executable Mach-O/PE runtime trees and invokes toolchain utilities."
        ),
        PowerCLIBoundaryRule(
            capability: "dyld Interposers (`libtcp_noopt.dylib`) & `libgnutls.30.dylib` Relinking",
            owner: "later CLI",
            reason: "Requires `install_name_tool` / `otool` / runtime binary patching."
        ),
        PowerCLIBoundaryRule(
            capability: "Strict Code-Signing Verification (`codesign --verify --deep --strict`)",
            owner: "later CLI",
            reason: "Subprocess signing tools are not part of Fallacy.app."
        ),
    ]
}

/// Read-only structured handoff bundle exported by Fallacy for `fallacy-cli` or Was HOSS sessions.
public struct HossDiagnosticPacket: Codable, Sendable, Equatable {
    public static let schemaVersion = 1

    public let schemaVersion: Int
    public let generatedAt: Date
    public let fallacyVersion: String
    public let hardware: HardwareSnapshot
    public let auditedBundles: [AppBundleAuditReport]
    public let discoveredGames: [DiscoveredGame]
    public let activeProfileID: String?
    public let activeProfileDiffLines: [String]
    public let boundaryNotes: [PowerCLIBoundaryRule]
    public let recommendedCLICommands: [String]

    public init(
        fallacyVersion: String = "0.1.0",
        hardware: HardwareSnapshot,
        auditedBundles: [AppBundleAuditReport],
        discoveredGames: [DiscoveredGame],
        activeProfile: GameTuningProfile?,
        recommendedCLICommands: [String] = [
            "fallacy-cli verify-bundle --packet ./fallacy-hoss-packet.json",
            "fallacy-cli audit-tls-gnutls --packet ./fallacy-hoss-packet.json",
        ]
    ) {
        self.schemaVersion = Self.schemaVersion
        self.generatedAt = Date()
        self.fallacyVersion = fallacyVersion
        self.hardware = hardware
        self.auditedBundles = auditedBundles
        self.discoveredGames = discoveredGames
        self.activeProfileID = activeProfile?.id
        self.activeProfileDiffLines = activeProfile?.pendingDiffLines.map {
            ($0.kind == .removed ? "- " : "+ ") + $0.text
        } ?? []
        self.boundaryNotes = PowerCLIBoundarySpec.rules
        self.recommendedCLICommands = recommendedCLICommands
    }

    public func toPrettyJSON() throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}

/// Formal graduation contract promoting a Was HOSS breakthrough into a permanent Speed-1 catalog profile.
public struct ProfileGraduationSpec: Codable, Sendable, Equatable {
    public let profileID: String
    public let targetCatalogPath: String
    public let requiredArtifacts: [String]
    public let mandatoryRegressionGuards: [String]

    public static func defaultSpec(for profileID: String) -> ProfileGraduationSpec {
        ProfileGraduationSpec(
            profileID: profileID,
            targetCatalogPath: "Sources/FallacyKit/Profiles/Catalog/\(profileID).json",
            requiredArtifacts: [
                "Schema-validated ProfileRecipe JSON with explicit enum bounds for every knob.",
                "Temp-fixture round-trip unit test proving byte-identical SHA-256 BackupStore rollback.",
                "Negative guardrail regression test rejecting known engine failure modes.",
                "Measured before/after hardware context (SoC, macOS version, EDID nits, runtime).",
            ],
            mandatoryRegressionGuards: [
                "Zero raw shell commands.",
                "Explicit Mac App Store container read-only boundary check.",
                "ProcessGuard active check before any file mutation.",
            ]
        )
    }
}
