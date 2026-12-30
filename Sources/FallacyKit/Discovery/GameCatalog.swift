import Foundation

/// Finds installed games without treating every Mac app as a game.
public enum GameCatalog {
    public static let skippedSteamAppIDs: Set<String> = [
        "228980", // Steamworks Common Redistributables
        "1070560", "1391110", "1628350", "1493710", "1826330",
    ]

    public static func discover(
        roots: LibraryRootStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [DiscoveredGame] {
        var games = LibraryScanner.scanLibraries(roots, includeInstalledFolders: false)
        games.append(contentsOf: steamGames(home: home))
        games.append(contentsOf: categorizedGameApps(home: home))
        games.append(contentsOf: myGamesFolders(home: home))
        games.append(contentsOf: supportFoldersWithGameSettings(home: home))
        games.append(contentsOf: extraRootGames(roots: roots))
        return deduplicated(games)
    }

    public static func deduplicated(_ games: [DiscoveredGame]) -> [DiscoveredGame] {
        var best: [String: DiscoveredGame] = [:]
        var order: [String] = []
        for game in games {
            let key = dedupeKey(game)
            if let existing = best[key] {
                best[key] = preferred(existing, game)
            } else {
                best[key] = game
                order.append(key)
            }
        }
        return order.compactMap { best[$0] }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// Native installs still collapse by title. Distinct Wine registries stay separate
    /// so two Far Cry or Red Dead prefixes are both patchable.
    public static func dedupeKey(_ game: DiscoveredGame) -> String {
        if let registry = game.registryPath, !registry.isEmpty {
            return "registry:\(registry)"
        }
        if let bottle = game.bottleConfPath, !bottle.isEmpty {
            return "bottle:\(bottle)"
        }
        return "title:\(normalizedTitle(game.title))"
    }

    public static func normalizedTitle(_ title: String) -> String {
        title.lowercased()
            .replacingOccurrences(of: " (mac)", with: "")
            .replacingOccurrences(of: "™", with: "")
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "", options: .regularExpression)
    }

    public static func isGameCategory(_ category: String?) -> Bool {
        guard let category else { return false }
        return category.lowercased().contains("game")
    }

    public static func steamGames(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [DiscoveredGame] {
        var games: [DiscoveredGame] = []
        for library in steamLibraryRoots(home: home, fileManager: fileManager) {
            let steamapps = library.appending(path: "steamapps")
            guard let items = try? fileManager.contentsOfDirectory(at: steamapps, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for item in items where item.lastPathComponent.hasPrefix("appmanifest_") && item.pathExtension.lowercased() == "acf" {
                guard let parsed = parseAppManifest(item) else { continue }
                if skippedSteamAppIDs.contains(parsed.appID) { continue }
                if looksLikeSteamTool(parsed.name) { continue }
                let install = steamapps.appending(path: "common/\(parsed.installDir)")
                let root = fileManager.fileExists(atPath: install.path) ? install : steamapps
                let files = GameSettingsLocator.findSettingsFiles(in: root)
                games.append(DiscoveredGame(
                    id: "steam-\(parsed.appID)",
                    title: parsed.name,
                    profileID: LibraryScanner.inferredProfileID(for: files),
                    sourceKind: .nativeMac,
                    rootPath: root.path,
                    configPaths: files.map(\.path),
                    isWritable: true,
                    os28Readiness: .os28ReadyNative
                ))
            }
        }
        return games
    }

    public static func categorizedGameApps(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [DiscoveredGame] {
        var games: [DiscoveredGame] = []
        for folder in [home.appending(path: "Applications"), URL(fileURLWithPath: "/Applications")] {
            guard let items = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for app in items where app.pathExtension.lowercased() == "app" {
                let info = app.appending(path: "Contents/Info.plist")
                guard let category = applicationCategory(at: info), isGameCategory(category) else { continue }
                let title = appDisplayName(app) ?? app.deletingPathExtension().lastPathComponent
                let support = home.appending(path: "Library/Application Support/\(title)")
                let searchRoot = fileManager.fileExists(atPath: support.path) ? support : app
                let files = GameSettingsLocator.findSettingsFiles(in: searchRoot)
                games.append(DiscoveredGame(
                    id: "app-\(app.path)",
                    title: title,
                    profileID: LibraryScanner.inferredProfileID(for: files),
                    sourceKind: .nativeMac,
                    rootPath: searchRoot.path,
                    configPaths: files.map(\.path),
                    isWritable: true,
                    os28Readiness: .os28ReadyNative
                ))
            }
        }
        return games
    }

    public static func myGamesFolders(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [DiscoveredGame] {
        let myGames = home.appending(path: "Documents/My Games")
        guard let items = try? fileManager.contentsOfDirectory(at: myGames, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        return items.compactMap { item in
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue else { return nil }
            let files = GameSettingsLocator.findSettingsFiles(in: item)
            return DiscoveredGame(
                id: "mygames-\(item.path)",
                title: item.lastPathComponent,
                profileID: LibraryScanner.inferredProfileID(for: files),
                sourceKind: .nativeMac,
                rootPath: item.path,
                configPaths: files.map(\.path),
                isWritable: true,
                os28Readiness: .os28ReadyNative
            )
        }
    }

    public static func supportFoldersWithGameSettings(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [DiscoveredGame] {
        let support = home.appending(path: "Library/Application Support")
        guard let items = try? fileManager.contentsOfDirectory(at: support, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        return items.compactMap { item in
            let name = item.lastPathComponent
            if ["Steam", "CrossOver", "Fallacy", "Figma", "Code", "Cursor"].contains(name) { return nil }
            let files = GameSettingsLocator.findSettingsFiles(in: item).filter { !shouldSkipSettingsPath($0.path) }
            guard files.contains(where: { looksLikeGameSettings(url: $0) }) else { return nil }
            return DiscoveredGame(
                id: "support-\(item.path)",
                title: name,
                profileID: LibraryScanner.inferredProfileID(for: files),
                sourceKind: .nativeMac,
                rootPath: item.path,
                configPaths: files.map(\.path),
                isWritable: true,
                os28Readiness: .os28ReadyNative
            )
        }
    }

    public static func extraRootGames(roots: LibraryRootStore) -> [DiscoveredGame] {
        roots.extraRootPaths.compactMap { path in
            let url = URL(fileURLWithPath: path)
            let files = GameSettingsLocator.findSettingsFiles(in: url)
            let title = url.pathExtension.lowercased() == "app" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
            return DiscoveredGame(
                id: "added-\(url.path)",
                title: title,
                profileID: LibraryScanner.inferredProfileID(for: files),
                sourceKind: .nativeMac,
                rootPath: url.path,
                configPaths: files.map(\.path),
                isWritable: true,
                os28Readiness: .unknown
            )
        }
    }

    public static func shouldSkipSettingsPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.contains("/steam.appbundle/")
            || lower.contains("/steamapps/content/")
            || lower.contains("/steam/userdata/")
            || lower.contains("/config_default.cfg")
            || lower.contains("/modsettings.cfg")
    }

    public static func titleFromSettingsPath(_ path: String) -> String {
        let parts = URL(fileURLWithPath: path).pathComponents
        if let idx = parts.firstIndex(where: { $0.lowercased() == "common" }), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        if let idx = parts.firstIndex(where: { $0.lowercased() == "my games" }), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        if let idx = parts.firstIndex(where: { $0.lowercased() == "machinegames" }), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        let skip: Set<String> = ["cfg", "base", "hl1", "hl2", "players", "settings", "config", "userdata"]
        for part in parts.reversed() {
            if skip.contains(part.lowercased()) { continue }
            if part == "/" { continue }
            if part.contains(".") && part.lowercased().hasSuffix(".cfg") { continue }
            return part
        }
        return URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
    }

    public static func looksLikeGameSettings(url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if ["gamerprofile.xml", "videoconfig_mac.cfg", "videoconfig.cfg", "graphicsettings.lsx", "tkgraphicssettings.mxml", "gameusersettings.ini"].contains(name) {
            return true
        }
        if name.hasPrefix("videoconfig") { return true }
        guard let document = try? GameSettingsCodec.load(from: url), document.isReadable else { return false }
        let graphicsTokens = ["motionblur", "vsync", "shadow", "texture", "fov", "fps", "msaa", "aniso", "fxaa", "smaa", "resolution", "refresh"]
        return document.entries.contains { entry in
            let key = entry.key.lowercased()
            return graphicsTokens.contains { key.contains($0) }
        }
    }

    private static func preferred(_ lhs: DiscoveredGame, _ rhs: DiscoveredGame) -> DiscoveredGame {
        let leftScore = score(lhs)
        let rightScore = score(rhs)
        let winner = rightScore > leftScore ? rhs : lhs
        let other = winner.id == lhs.id ? rhs : lhs
        var paths = winner.configPaths
        for path in other.configPaths where !paths.contains(path) {
            paths.append(path)
        }
        return DiscoveredGame(
            id: winner.id,
            title: nicerTitle(winner.title, other.title),
            profileID: winner.profileID ?? other.profileID,
            sourceKind: winner.sourceKind,
            rootPath: winner.rootPath,
            configPaths: paths,
            registryPath: winner.registryPath ?? other.registryPath,
            bottleConfPath: winner.bottleConfPath ?? other.bottleConfPath,
            isWritable: winner.isWritable || other.isWritable,
            readOnlyReason: winner.readOnlyReason,
            isHadronInprocSync: winner.isHadronInprocSync || other.isHadronInprocSync,
            os28Readiness: winner.os28Readiness
        )
    }

    private static func score(_ game: DiscoveredGame) -> Int {
        var value = game.configPaths.count * 3
        if game.profileID != nil { value += 8 }
        if game.sourceKind == .crossOverBottle || game.sourceKind == .standalonePrefix { value += 4 }
        if game.id.hasPrefix("steam-") { value += 3 }
        if game.title.contains("Mac") { value += 1 }
        return value
    }

    private static func nicerTitle(_ a: String, _ b: String) -> String {
        if a.count != b.count { return a.count > b.count ? a : b }
        return a
    }

    private static func steamLibraryRoots(home: URL, fileManager: FileManager) -> [URL] {
        var roots = [home.appending(path: "Library/Application Support/Steam")]
        let vdf = home.appending(path: "Library/Application Support/Steam/steamapps/libraryfolders.vdf")
        if let text = try? String(contentsOf: vdf, encoding: .utf8) {
            for match in matches(pattern: #""path"\s+"([^"]+)""#, in: text) {
                roots.append(URL(fileURLWithPath: match[1]))
            }
        }
        var seen: Set<String> = []
        return roots.filter { seen.insert($0.path).inserted && fileManager.fileExists(atPath: $0.path) }
    }

    private static func parseAppManifest(_ url: URL) -> (appID: String, name: String, installDir: String)? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let appID = firstMatch(#""appid"\s+"([^"]+)""#, in: text) ?? url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "appmanifest_", with: "")
        guard let name = firstMatch(#""name"\s+"([^"]+)""#, in: text) else { return nil }
        let installDir = firstMatch(#""installdir"\s+"([^"]+)""#, in: text) ?? name
        return (appID, name, installDir)
    }

    private static func looksLikeSteamTool(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("redistributable") || lower.contains("steamworks") || lower.contains("proton") || lower.contains("steam linux runtime")
    }

    private static func applicationCategory(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return plist["LSApplicationCategoryType"] as? String
    }

    private static func appDisplayName(_ app: URL) -> String? {
        let info = app.appending(path: "Contents/Info.plist")
        guard let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        matches(pattern: pattern, in: text).first?[1]
    }

    private static func matches(pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).map { match in
            (0..<match.numberOfRanges).compactMap { idx in
                guard let range = Range(match.range(at: idx), in: text) else { return nil }
                return String(text[range])
            }
        }
    }
}
