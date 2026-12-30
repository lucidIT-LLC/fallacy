import Foundation

public enum MachOSliceKind: String, Codable, Sendable, Equatable {
    case arm64
    case x86_64
    case universal
    case notMachO
}

public enum BinaryAuditRole: String, Codable, Sendable, Equatable {
    case launcher = "Launcher"
    case wineRuntime = "Wine Runtime"
    case graphicsLayer = "Graphics Layer"
    case staticRecomp = "Static Recomp"
    case readOnlyAsset = "Read-Only Asset"
    case library = "Library"
}

public struct BinaryAuditEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let relativePath: String
    public let sliceKind: MachOSliceKind
    public let role: BinaryAuditRole
    public let isRosettaBlocker: Bool

    public init(
        relativePath: String,
        sliceKind: MachOSliceKind,
        role: BinaryAuditRole,
        isRosettaBlocker: Bool
    ) {
        self.id = relativePath
        self.relativePath = relativePath
        self.sliceKind = sliceKind
        self.role = role
        self.isRosettaBlocker = isRosettaBlocker
    }
}

public enum OS28Readiness: String, Codable, Sendable, Equatable {
    case os28ReadyNative = "os28_ready_native"
    case os28ReadyARM64EC = "os28_ready_arm64ec"
    case os28ReadyStaticRecomp = "os28_ready_static_recomp"
    case rosettaBlocked = "rosetta_blocked"
    case unknown = "unknown"

    public var label: String {
        switch self {
        case .os28ReadyNative: "OS28-Ready (arm64)"
        case .os28ReadyARM64EC: "OS28-Ready (ARM64EC+FEX)"
        case .os28ReadyStaticRecomp: "OS28-Ready (Static Recomp)"
        case .rosettaBlocked: "Rosetta Blocked"
        case .unknown: "Unverified"
        }
    }

    public var isReady: Bool {
        switch self {
        case .os28ReadyNative, .os28ReadyARM64EC, .os28ReadyStaticRecomp: true
        case .rosettaBlocked, .unknown: false
        }
    }
}

public struct AppBundleAuditReport: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let bundleName: String
    public let path: String
    public let readiness: OS28Readiness
    public let graphicsLayer: String
    public let syncRuntime: String?
    public let arm64BinaryCount: Int
    public let universalBinaryCount: Int
    public let x86OnlyBinaryCount: Int
    public let readOnlyAssetCount: Int
    public let x86OnlyPaths: [String]
    public let entries: [BinaryAuditEntry]
    public let advisory: String

    public init(
        id: String,
        bundleName: String,
        path: String,
        readiness: OS28Readiness,
        graphicsLayer: String = "Native Metal",
        syncRuntime: String? = nil,
        arm64BinaryCount: Int,
        universalBinaryCount: Int,
        x86OnlyBinaryCount: Int,
        readOnlyAssetCount: Int = 0,
        x86OnlyPaths: [String],
        entries: [BinaryAuditEntry] = [],
        advisory: String = ""
    ) {
        self.id = id
        self.bundleName = bundleName
        self.path = path
        self.readiness = readiness
        self.graphicsLayer = graphicsLayer
        self.syncRuntime = syncRuntime
        self.arm64BinaryCount = arm64BinaryCount
        self.universalBinaryCount = universalBinaryCount
        self.x86OnlyBinaryCount = x86OnlyBinaryCount
        self.readOnlyAssetCount = readOnlyAssetCount
        self.x86OnlyPaths = x86OnlyPaths
        self.entries = entries
        self.advisory = advisory
    }
}

/// Pure-Swift Mach-O header parser (MH_MAGIC_64, FAT_MAGIC, FAT_CIGAM, FAT_MAGIC_64)
/// and macOS 28 Zero-Rosetta classifier. Runs 100% inside App Sandbox with zero subprocesses.
public enum MachOAuditor {
    private static let mhMagic64: UInt32 = 0xFEEDFACF
    private static let mhCigam64: UInt32 = 0xCFFAEDFE
    private static let fatMagic: UInt32 = 0xCAFEBABE
    private static let fatCigam: UInt32 = 0xBEBAFECA
    private static let fatMagic64: UInt32 = 0xCAFEBABF
    private static let fatCigam64: UInt32 = 0xBFBAFECA

    private static let cpuTypeX86_64: UInt32 = 0x0100_0007
    private static let cpuTypeARM64: UInt32 = 0x0100_000C

    public static func inspectBinary(at url: URL) -> MachOSliceKind {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .notMachO }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4096), header.count >= 8 else { return .notMachO }
        return inspectHeaderData(header)
    }

    public static func inspectHeaderData(_ data: Data) -> MachOSliceKind {
        guard data.count >= 8 else { return .notMachO }
        let magic = readUInt32LE(data, at: 0)

        if magic == mhMagic64 {
            let cpu = readUInt32LE(data, at: 4)
            if cpu == cpuTypeARM64 { return .arm64 }
            if cpu == cpuTypeX86_64 { return .x86_64 }
            return .notMachO
        }
        if magic == mhCigam64 {
            let cpu = readUInt32BE(data, at: 4)
            if cpu == cpuTypeARM64 { return .arm64 }
            if cpu == cpuTypeX86_64 { return .x86_64 }
            return .notMachO
        }

        if magic == fatCigam || magic == fatMagic {
            let isBigEndian = (magic == fatCigam)
            let count = Int(isBigEndian ? readUInt32BE(data, at: 4) : readUInt32LE(data, at: 4))
            guard count > 0, count <= 32 else { return .notMachO }
            return classifyFatSlices(data: data, count: count, stride: 20, bigEndian: isBigEndian)
        }
        if magic == fatCigam64 || magic == fatMagic64 {
            let isBigEndian = (magic == fatCigam64)
            let count = Int(isBigEndian ? readUInt32BE(data, at: 4) : readUInt32LE(data, at: 4))
            guard count > 0, count <= 32 else { return .notMachO }
            return classifyFatSlices(data: data, count: count, stride: 32, bigEndian: isBigEndian)
        }

        return .notMachO
    }

    private static func classifyFatSlices(data: Data, count: Int, stride: Int, bigEndian: Bool) -> MachOSliceKind {
        var hasARM64 = false
        var hasX86_64 = false
        for i in 0..<count {
            let offset = 8 + i * stride
            guard offset + 4 <= data.count else { break }
            let cpu = bigEndian ? readUInt32BE(data, at: offset) : readUInt32LE(data, at: offset)
            if cpu == cpuTypeARM64 { hasARM64 = true }
            if cpu == cpuTypeX86_64 { hasX86_64 = true }
        }
        if hasARM64 && hasX86_64 { return .universal }
        if hasARM64 { return .arm64 }
        if hasX86_64 { return .x86_64 }
        return .notMachO
    }

    public static func auditAppBundle(at bundleURL: URL) -> AppBundleAuditReport {
        let fm = FileManager.default
        let name = bundleURL.lastPathComponent
        let resolvedBundleURL = bundleURL.resolvingSymlinksInPath().standardizedFileURL
        let basePath = resolvedBundleURL.path

        // Check for CrossOver bottle directory (cxbottle.conf) vs .app bundle.
        let cxConf = resolvedBundleURL.appending(path: "cxbottle.conf")
        if resolvedBundleURL.pathExtension.lowercased() != "app", fm.fileExists(atPath: cxConf.path) {
            return auditCrossOverBottle(at: resolvedBundleURL, confURL: cxConf)
        }

        let roots = [
            resolvedBundleURL.appending(path: "Contents/MacOS"),
            resolvedBundleURL.appending(path: "Contents/Frameworks"),
            resolvedBundleURL.appending(path: "Contents/SharedSupport"),
            resolvedBundleURL.appending(path: "Contents/Resources"),
        ]

        var rawEntries: [(relativePath: String, slice: MachOSliceKind, lowerName: String)] = []
        var hasARM64ECFEX = false
        var hasStaticRecompLoader = false
        var hasD3DMetal = false
        var hasDXMT = false
        var hasMullion = false
        var hasHadronInprocSync = false
        var hasCrossOverMsync = false

        for root in roots {
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for case let fileURL as URL in enumerator {
                let lower = fileURL.lastPathComponent.lowercased()
                let resolvedFilePath = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
                let rel = resolvedFilePath.hasPrefix(basePath + "/")
                    ? String(resolvedFilePath.dropFirst(basePath.count + 1))
                    : fileURL.lastPathComponent
                let lowerRel = rel.lowercased()

                // Skip huge Windows game data trees unless we want static-recomp asset recognition.
                if lowerRel.contains("drive_c/") && !lowerRel.contains("system32/") {
                    continue
                }

                if lower.contains("xtajit64") || lower.contains("arm64ecfex") || lower.contains("wow64fex") || lowerRel.contains("fex-emu") {
                    hasARM64ECFEX = true
                }
                if lower.contains("recomp") || lower.contains("bo3_loader") {
                    hasStaticRecompLoader = true
                }
                if lower.contains("d3dmetal") || lower.contains("libd3dshared") {
                    hasD3DMetal = true
                }
                if lower.contains("winemetal") || lower.contains("mtld3d") || lowerRel.contains("/dxmt/") {
                    hasDXMT = true
                }
                if lower.contains("mullion") {
                    hasMullion = true
                }
                if lowerRel.contains("hadron") || lowerRel.contains("runtime/dist") {
                    hasHadronInprocSync = true
                }
                if lowerRel.contains("crossover") || lower.contains("wineserver-arm64") {
                    hasCrossOverMsync = true
                }

                guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      vals.isRegularFile == true,
                      vals.isSymbolicLink != true else { continue }

                let ext = fileURL.pathExtension.lowercased()
                let isCandidate = ext.isEmpty || ext == "dylib" || ext == "so" || ext == "framework"
                guard isCandidate else { continue }

                let slice = inspectBinary(at: fileURL)
                guard slice != .notMachO else { continue }
                rawEntries.append((relativePath: rel, slice: slice, lowerName: lower))
            }
        }

        // Second pass: classify roles and distinguish read-only static-recomp assets from real Rosetta blockers.
        var entries: [BinaryAuditEntry] = []
        var arm64Count = 0
        var universalCount = 0
        var readOnlyAssetCount = 0
        var x86BlockerPaths: [String] = []

        for item in rawEntries {
            let lowerRel = item.relativePath.lowercased()
            let role: BinaryAuditRole
            if hasStaticRecompLoader && lowerRel.contains("gamedata/") && item.slice == .x86_64 {
                role = .readOnlyAsset
            } else if item.lowerName.contains("recomp") || item.lowerName.contains("bo3_loader") {
                role = .staticRecomp
            } else if lowerRel.hasPrefix("contents/macos/") {
                role = .launcher
            } else if item.lowerName.contains("d3dmetal") || item.lowerName.contains("d3dshared")
                        || item.lowerName.contains("winemetal") || item.lowerName.contains("mtld3d")
                        || item.lowerName.contains("mullion") {
                role = .graphicsLayer
            } else if lowerRel.contains("wine") || item.lowerName.contains("fex") || item.lowerName.contains("wineserver") {
                role = .wineRuntime
            } else {
                role = .library
            }

            let isBlocker = (item.slice == .x86_64 && role != .readOnlyAsset)
            switch item.slice {
            case .arm64: arm64Count += 1
            case .universal: universalCount += 1
            case .x86_64:
                if role == .readOnlyAsset {
                    readOnlyAssetCount += 1
                } else {
                    x86BlockerPaths.append(item.relativePath)
                }
            case .notMachO: break
            }

            entries.append(BinaryAuditEntry(
                relativePath: item.relativePath,
                sliceKind: item.slice,
                role: role,
                isRosettaBlocker: isBlocker
            ))
        }

        let graphicsLayer: String = {
            if hasD3DMetal && hasDXMT { return "D3DMetal + DXMT" }
            if hasD3DMetal { return "Apple D3DMetal" }
            if hasMullion { return "Mullion (D3D12\u{2192}Metal)" }
            if hasDXMT { return "DXMT (D3D11\u{2192}Metal)" }
            return "Native Metal"
        }()

        let syncRuntime: String? = {
            if hasHadronInprocSync { return "Hadron inproc_sync" }
            if hasCrossOverMsync { return "CrossOver WINEMSYNC" }
            return nil
        }()

        let readiness: OS28Readiness
        let advisory: String
        if !x86BlockerPaths.isEmpty {
            readiness = .rosettaBlocked
            advisory = "Found \(x86BlockerPaths.count) x86_64-only executable/library binary(s). Migrate to native arm64 or ARM64EC + FEX before macOS 28 retires Rosetta 2."
        } else if arm64Count + universalCount == 0 {
            readiness = .unknown
            advisory = "No Mach-O binaries found (may be a script launcher or Steam URL stub)."
        } else if hasStaticRecompLoader {
            readiness = .os28ReadyStaticRecomp
            advisory = readOnlyAssetCount > 0
                ? "Native arm64 static recompiler verified; \(readOnlyAssetCount) x86_64 GameData image(s) classified as read-only assets (never executed by Rosetta)."
                : "Native arm64 static recompiler verified with zero Rosetta dependencies."
        } else if hasARM64ECFEX {
            readiness = .os28ReadyARM64EC
            advisory = "Zero Rosetta blockers — pure arm64 Wine/wineserver with ARM64EC + FEX translation."
        } else {
            readiness = .os28ReadyNative
            advisory = "Pure arm64 native Apple Silicon bundle — macOS 28 ready."
        }

        // Prioritize blockers, launchers, graphics, and Wine runtime at the top of the inspection tree.
        let sortedEntries = entries.sorted { a, b in
            if a.isRosettaBlocker != b.isRosettaBlocker { return a.isRosettaBlocker }
            if a.role != b.role { return a.role.rawValue < b.role.rawValue }
            return a.relativePath < b.relativePath
        }

        return AppBundleAuditReport(
            id: basePath,
            bundleName: name,
            path: basePath,
            readiness: readiness,
            graphicsLayer: graphicsLayer,
            syncRuntime: syncRuntime,
            arm64BinaryCount: arm64Count,
            universalBinaryCount: universalCount,
            x86OnlyBinaryCount: x86BlockerPaths.count,
            readOnlyAssetCount: readOnlyAssetCount,
            x86OnlyPaths: x86BlockerPaths.sorted(),
            entries: Array(sortedEntries.prefix(120)),
            advisory: advisory
        )
    }

    private static func auditCrossOverBottle(at bottleURL: URL, confURL: URL) -> AppBundleAuditReport {
        let text = (try? String(contentsOf: confURL, encoding: .utf8)) ?? ""
        let lower = text.lowercased()
        let isARM64 = lower.contains("\"winearch\" = \"arm64\"") || lower.contains("winearch=arm64")
        let graphics: String = {
            if lower.contains("d3dmetal") { return "CrossOver D3DMetal" }
            if lower.contains("dxmt") { return "CrossOver DXMT" }
            return "CrossOver Bottle"
        }()
        let hasMsync = lower.contains("winemsync") && lower.contains("= \"1\"")
        let readiness: OS28Readiness = isARM64 ? .os28ReadyARM64EC : .rosettaBlocked
        let advisory = isARM64
            ? "CrossOver ARM64EC bottle (`WineArch=arm64`) — macOS 28 ready."
            : "CrossOver bottle uses x86_64 WineArch (Rosetta required). Recreate as an ARM64 bottle for macOS 28."

        return AppBundleAuditReport(
            id: bottleURL.standardizedFileURL.path,
            bundleName: "\(bottleURL.lastPathComponent) (Bottle)",
            path: bottleURL.standardizedFileURL.path,
            readiness: readiness,
            graphicsLayer: graphics,
            syncRuntime: hasMsync ? "WINEMSYNC=1" : "CrossOver Default",
            arm64BinaryCount: isARM64 ? 1 : 0,
            universalBinaryCount: 0,
            x86OnlyBinaryCount: isARM64 ? 0 : 1,
            readOnlyAssetCount: 0,
            x86OnlyPaths: isARM64 ? [] : ["cxbottle.conf (WineArch != arm64)"],
            entries: [],
            advisory: advisory
        )
    }

    public static func scanDirectoryForAppBundles(at rootURL: URL, maxDepth: Int = 2) -> [AppBundleAuditReport] {
        var targets: [URL] = []
        let fm = FileManager.default
        if rootURL.pathExtension.lowercased() == "app" || fm.fileExists(atPath: rootURL.appending(path: "cxbottle.conf").path) {
            targets.append(rootURL)
        } else {
            collectTargets(in: rootURL, depth: 0, maxDepth: maxDepth, into: &targets)
        }
        return targets.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { auditAppBundle(at: $0) }
    }

    private static func collectTargets(in dir: URL, depth: Int, maxDepth: Int, into results: inout [URL]) {
        guard depth <= maxDepth else { return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for item in items {
            if item.pathExtension.lowercased() == "app" {
                results.append(item)
            } else if fm.fileExists(atPath: item.appending(path: "cxbottle.conf").path) {
                results.append(item)
            } else if depth < maxDepth,
                      (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                collectTargets(in: item, depth: depth + 1, maxDepth: maxDepth, into: &results)
            }
        }
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }
}
