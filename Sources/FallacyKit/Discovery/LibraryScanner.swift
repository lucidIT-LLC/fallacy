import Foundation

public enum DiscoveredSourceKind: String, Codable, Sendable, Equatable {
    case crossOverBottle = "CrossOver Bottle"
    case standalonePrefix = "Standalone Prefix"
    case nativeMac = "Native Mac"
    case masContainer = "MAS Container (Read-Only)"
}

public struct DiscoveredGame: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let profileID: String?
    public let sourceKind: DiscoveredSourceKind
    public let rootPath: String
    public let configPaths: [String]
    public let registryPath: String?
    public let bottleConfPath: String?
    public let isWritable: Bool
    public let readOnlyReason: String?
    public let isHadronInprocSync: Bool
    public let os28Readiness: OS28Readiness

    public init(
        id: String,
        title: String,
        profileID: String?,
        sourceKind: DiscoveredSourceKind,
        rootPath: String,
        configPaths: [String],
        registryPath: String? = nil,
        bottleConfPath: String? = nil,
        isWritable: Bool,
        readOnlyReason: String? = nil,
        isHadronInprocSync: Bool = false,
        os28Readiness: OS28Readiness = .unknown
    ) {
        self.id = id
        self.title = title
        self.profileID = profileID
        self.sourceKind = sourceKind
        self.rootPath = rootPath
        self.configPaths = configPaths
        self.registryPath = registryPath
        self.bottleConfPath = bottleConfPath
        self.isWritable = isWritable
        self.readOnlyReason = readOnlyReason
        self.isHadronInprocSync = isHadronInprocSync
        self.os28Readiness = os28Readiness
    }
}

/// Scans default and extra library folders for CrossOver bottles, standalone Wine/Hadron prefixes,
/// native Mac game configs (Steam/GOG/standalone), and honestly tags Mac App Store containers as read-only.
public enum LibraryScanner {
    public static func isMASContainerPath(_ path: String) -> Bool {
        let normalized = (path as NSString).standardizingPath
        return normalized.contains("/Library/Containers/") || normalized.contains("/Library/Group Containers/")
    }

    public static func scanLibraries(_ roots: LibraryRootStore, includeInstalledFolders: Bool = true) -> [DiscoveredGame] {
        var found: [DiscoveredGame] = []
        var seenIDs: Set<String> = []
        for path in roots.libraryRootPaths {
            let rootURL = URL(fileURLWithPath: path)
            for game in scan(rootURL: rootURL) where seenIDs.insert(game.id).inserted {
                found.append(enrich(game))
            }
        }
        if includeInstalledFolders, roots.includeDefaultRoots {
            return GameCatalog.discover(roots: roots)
        }
        return found.sorted { $0.title < $1.title }
    }

    public static func inferredProfileID(for files: [URL]) -> String? {
        inferProfile(from: files, fallbackName: files.first?.deletingLastPathComponent().lastPathComponent ?? "").profileID
    }

    private static func enrich(_ game: DiscoveredGame) -> DiscoveredGame {
        var paths = game.configPaths
        let extra = GameSettingsLocator.findSettingsFiles(in: URL(fileURLWithPath: game.rootPath)).map(\.path)
        for path in extra where !paths.contains(path) {
            paths.append(path)
        }
        guard paths != game.configPaths else { return game }
        return DiscoveredGame(
            id: game.id,
            title: game.title,
            profileID: game.profileID ?? inferredProfileID(for: paths.map { URL(fileURLWithPath: $0) }),
            sourceKind: game.sourceKind,
            rootPath: game.rootPath,
            configPaths: paths,
            registryPath: game.registryPath,
            bottleConfPath: game.bottleConfPath,
            isWritable: game.isWritable,
            readOnlyReason: game.readOnlyReason,
            isHadronInprocSync: game.isHadronInprocSync,
            os28Readiness: game.os28Readiness
        )
    }

    public static func scanBookmarks(_ bookmarks: LibraryRootStore) -> [DiscoveredGame] {
        scanLibraries(bookmarks)
    }

    public static func scan(rootURL: URL) -> [DiscoveredGame] {
        let fm = FileManager.default
        let resolvedRoot = rootURL.resolvingSymlinksInPath().standardizedFileURL
        var results: [DiscoveredGame] = []

        // Check if root itself is a MAS container
        if isMASContainerPath(resolvedRoot.path) {
            results.append(DiscoveredGame(
                id: "mas-\(resolvedRoot.path)",
                title: resolvedRoot.lastPathComponent,
                profileID: nil,
                sourceKind: .masContainer,
                rootPath: resolvedRoot.path,
                configPaths: [],
                isWritable: false,
                readOnlyReason: "Mac App Store sandboxed container (~/Library/Containers) — hardware-advised read-only.",
                os28Readiness: .os28ReadyNative
            ))
            return results
        }

        // 1. Check for CrossOver bottles (cxbottle.conf) or standalone Wine prefixes (system.reg + drive_c)
        let candidates = prefixSearchDirectories(at: resolvedRoot, maxDepth: maxPrefixSearchDepth)
        var consumedRoots: Set<String> = []

        for dir in candidates {
            let cxConf = dir.appending(path: "cxbottle.conf")
            let sysReg = dir.appending(path: "system.reg")
            let driveC = dir.appending(path: "drive_c")

            if fm.fileExists(atPath: cxConf.path) {
                let audit = MachOAuditor.auditAppBundle(at: dir)
                let configs = findKnownConfigs(in: dir)
                let inferred = inferProfile(from: configs, fallbackName: bottleTitle(for: dir))
                results.append(DiscoveredGame(
                    id: "cx-\(dir.path)",
                    title: inferred.profileID == nil ? bottleTitle(for: dir, fallback: inferred.title) : inferred.title,
                    profileID: inferred.profileID,
                    sourceKind: .crossOverBottle,
                    rootPath: dir.path,
                    configPaths: configs.map(\.path),
                    registryPath: fm.fileExists(atPath: sysReg.path) ? sysReg.path : nil,
                    bottleConfPath: cxConf.path,
                    isWritable: true,
                    isHadronInprocSync: false,
                    os28Readiness: audit.readiness
                ))
                consumedRoots.insert(dir.resolvingSymlinksInPath().standardizedFileURL.path)
            } else if fm.fileExists(atPath: sysReg.path) && fm.fileExists(atPath: driveC.path) {
                let configs = findKnownConfigs(in: dir)
                let inferred = inferProfile(from: configs, fallbackName: bottleTitle(for: dir))
                let isHadron = dir.path.lowercased().contains("hadron")
                    || dir.path.lowercased().contains("kingdom come")
                    || fm.fileExists(atPath: dir.appending(path: "drive_c/KCD").path)
                results.append(DiscoveredGame(
                    id: "prefix-\(dir.path)",
                    title: inferred.profileID == nil ? bottleTitle(for: dir, fallback: inferred.title) : inferred.title,
                    profileID: inferred.profileID,
                    sourceKind: .standalonePrefix,
                    rootPath: dir.path,
                    configPaths: configs.map(\.path),
                    registryPath: sysReg.path,
                    bottleConfPath: nil,
                    isWritable: true,
                    isHadronInprocSync: isHadron,
                    os28Readiness: isHadron ? .os28ReadyARM64EC : .unknown
                ))
                consumedRoots.insert(dir.resolvingSymlinksInPath().standardizedFileURL.path)
            }
        }

        // 2. Scan for native Mac game config signatures, including readable settings outside the five curated profiles.
        let nativeConfigs = findKnownConfigs(in: resolvedRoot)
        var groupedNative: [String: [URL]] = [:]
        for cfg in nativeConfigs {
            let cfgPath = cfg.resolvingSymlinksInPath().standardizedFileURL.path
            if consumedRoots.contains(where: { cfgPath == $0 || cfgPath.hasPrefix($0 + "/") }) { continue }
            let inferred = inferProfile(from: [cfg], fallbackName: cfg.deletingLastPathComponent().lastPathComponent)
            let groupKey = inferred.profileID ?? cfg.deletingLastPathComponent().path
            groupedNative[groupKey, default: []].append(cfg)
        }
        for (_, configs) in groupedNative {
            guard let first = configs.first else { continue }
            let inferred = inferProfile(from: configs, fallbackName: GameCatalog.titleFromSettingsPath(first.path))
            let isMAS = configs.contains { isMASContainerPath($0.path) }
            let gameRoot = first.deletingLastPathComponent().path
            results.append(DiscoveredGame(
                id: "native-\(inferred.profileID ?? gameRoot)",
                title: inferred.title,
                profileID: inferred.profileID,
                sourceKind: isMAS ? .masContainer : .nativeMac,
                rootPath: gameRoot,
                configPaths: configs.map(\.path).sorted(),
                isWritable: !isMAS,
                readOnlyReason: isMAS ? "Mac App Store container — read-only hardware-advised." : nil,
                os28Readiness: .os28ReadyNative
            ))
        }

        return results
    }

    /// Prefix folders can sit several levels below Application Support, a Wine home, or a mounted volume.
    public static let maxPrefixSearchDepth = 8

    private static func prefixSearchDirectories(at root: URL, maxDepth: Int) -> [URL] {
        var dirs: [URL] = [root]
        func walk(_ current: URL, depth: Int) {
            guard depth < maxDepth else { return }
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: current,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            for item in items {
                guard (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                if shouldSkipPrefixWalkDirectory(item) { continue }
                dirs.append(item)
                if item.pathExtension.lowercased() == "app" { continue }
                if isWinePrefixDirectory(item) { continue }
                walk(item, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return dirs
    }

    private static func isWinePrefixDirectory(_ dir: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.appending(path: "cxbottle.conf").path) { return true }
        return fm.fileExists(atPath: dir.appending(path: "system.reg").path)
            && fm.fileExists(atPath: dir.appending(path: "drive_c").path)
    }

    private static func shouldSkipPrefixWalkDirectory(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if ["drive_c", "dosdevices", "caches", "logs", "steam", "steamlibrary"].contains(name) {
            return true
        }
        if name.hasPrefix("com.apple.") { return true }
        return LibraryRootStore.isSkippedVolumeName(url.lastPathComponent)
    }

    private static func bottleTitle(for dir: URL, fallback: String? = nil) -> String {
        let leaf = fallback ?? dir.lastPathComponent
        if !isGenericBottleFolderName(leaf) { return leaf }
        var current = dir
        for _ in 0..<6 {
            current = current.deletingLastPathComponent()
            let name = current.lastPathComponent
            if name.isEmpty || name == "/" { break }
            if !isGenericBottleFolderName(name) { return name }
        }
        return leaf
    }

    private static func isGenericBottleFolderName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if ["prefix", "pfx", "bottle", "bottles", "wine", "gptk", "gptk4", "arm64", "501"].contains(lower) {
            return true
        }
        if lower.hasPrefix("arm64-") || lower.hasPrefix("gptk") { return true }
        if lower.contains("preserved test profile") { return true }
        if lower.range(of: #"^\d+$"#, options: .regularExpression) != nil { return true }
        return false
    }

    private static let knownConfigFilenames: Set<String> = GameSettingsLocator.recognizedFilenames

    /// Config files live a handful of folders below a library root. Do not walk whole `.app` trees.
    public static let maxConfigSearchDepth = 12

    private static func findKnownConfigs(in root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var found: [URL] = []
        for case let fileURL as URL in enumerator {
            if enumerator.level > maxConfigSearchDepth {
                enumerator.skipDescendants()
                continue
            }
            let name = fileURL.lastPathComponent.lowercased()
            if GameCatalog.shouldSkipSettingsPath(fileURL.path) { continue }
            guard knownConfigFilenames.contains(name) || GameSettingsLocator.isRecognizedSettingsFile(fileURL) else { continue }
            // Avoid grabbing unrelated system.xml files outside Rockstar/RDR2 or test fixtures
            if name == "system.xml" {
                let pathLower = fileURL.path.lowercased()
                if !(pathLower.contains("red dead") || pathLower.contains("rdr2") || pathLower.contains("settings")) {
                    continue
                }
            }
            found.append(fileURL.resolvingSymlinksInPath().standardizedFileURL)
            if found.count >= 32 { break }
        }
        return found.sorted { $0.path < $1.path }
    }

    private static func inferProfile(from configs: [URL], fallbackName: String) -> (profileID: String?, title: String) {
        for cfg in configs {
            let name = cfg.lastPathComponent.lowercased()
            let full = cfg.path.lowercased()
            if name == "system.xml" && (full.contains("red dead") || full.contains("rdr2") || full.contains("rockstar")) {
                return ("rdr2", "Red Dead Redemption 2")
            }
            if name == "user.cfg" || (name == "attributes.xml" && full.contains("kingdom")) {
                return ("kcd1", "Kingdom Come: Deliverance")
            }
            if name == "graphicsettings.lsx" {
                return ("bg3-mac", "Baldur's Gate 3 (Mac)")
            }
            if name == "usersettings.json" && (full.contains("cyberpunk") || full.contains("cd projekt")) {
                return ("cyberpunk-mac", "Cyberpunk 2077 (Mac)")
            }
            if name == "tkgraphicssettings.mxml" {
                return ("nms-mac", "No Man's Sky (Mac)")
            }
        }
        return (nil, fallbackName)
    }
}

/// One library walk: discovered games plus OS28 bundle audits.
public struct LibraryDiscoveryResult: Sendable {
    public let games: [DiscoveredGame]
    public let audits: [AppBundleAuditReport]

    public init(games: [DiscoveredGame], audits: [AppBundleAuditReport]) {
        self.games = games
        self.audits = audits
    }

    public func os28Summary(selfBundleStatus: OS28Readiness) -> OS28FleetSummary {
        let blocked = audits.filter { $0.readiness == .rosettaBlocked }.count
        return OS28FleetSummary(
            scannedBundles: audits.count,
            os28ReadyCount: audits.count - blocked,
            rosettaBlockedCount: blocked,
            selfBundleStatus: selfBundleStatus
        )
    }
}

extension LibraryScanner {
    public static func discover(_ roots: LibraryRootStore) -> LibraryDiscoveryResult {
        let games = scanLibraries(roots)
        var audits: [AppBundleAuditReport] = []
        var seen: Set<String> = []
        for path in roots.libraryRootPaths {
            let reports = MachOAuditor.scanDirectoryForAppBundles(at: URL(fileURLWithPath: path), maxDepth: 2)
            for report in reports where seen.insert(report.id).inserted {
                audits.append(report)
            }
        }
        return LibraryDiscoveryResult(games: games, audits: audits)
    }
}
