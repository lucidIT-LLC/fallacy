import Foundation

public struct LocatedGameSettings: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let gameTitle: String
    public let path: String
    public let format: GameSettingsFormat
    public let isWritable: Bool
    public let unavailableReason: String?

    public init(
        gameTitle: String,
        path: String,
        format: GameSettingsFormat,
        isWritable: Bool,
        unavailableReason: String? = nil
    ) {
        self.gameTitle = gameTitle
        self.path = path
        self.format = format
        self.isWritable = isWritable
        self.unavailableReason = unavailableReason
    }
}

/// Finds readable settings files for installed games, including titles outside the five curated profiles.
public enum GameSettingsLocator {
    public static let maxSettingsFilesPerGame = 12

    public static let recognizedFilenames: Set<String> = [
        "system.xml",
        "attributes.xml",
        "user.cfg",
        "graphicsettings.lsx",
        "usersettings.json",
        "tkgraphicssettings.mxml",
        "gamerprofile.xml",
        "config.ini",
        "settings.ini",
        "graphics.ini",
        "video.ini",
        "renderer.ini",
        "gameusersettings.ini",
        "appoptions.txt",
        "graphicsoptions.txt",
        "videoconfig_mac.cfg",
        "videoconfig.cfg",
        "config.cfg",
    ]

    public static func extraSearchRoots(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [URL] {
        let candidates = [
            home.appending(path: "Documents/My Games"),
            home.appending(path: "Library/Application Support/Steam/steamapps/common"),
            home.appending(path: "Applications"),
            URL(fileURLWithPath: "/Applications"),
        ]
        return candidates.filter { fileManager.fileExists(atPath: $0.path) }
    }

    public static func locate(
        roots: LibraryRootStore,
        discoveredGames: [DiscoveredGame] = []
    ) -> [LocatedGameSettings] {
        var games = discoveredGames
        if games.isEmpty {
            games = LibraryScanner.scanLibraries(roots)
        }
        games = GameCatalog.deduplicated(games)

        var located: [LocatedGameSettings] = []
        var seen: Set<String> = []
        for game in games {
            for path in settingsPaths(for: game) where seen.insert(path).inserted {
                located.append(inspect(path: path, gameTitle: game.title, writableHint: game.isWritable))
            }
        }
        return located.sorted { $0.gameTitle < $1.gameTitle }
    }

    public static func settingsPaths(for game: DiscoveredGame) -> [String] {
        var paths = game.configPaths
        let root = URL(fileURLWithPath: game.rootPath)
        paths.append(contentsOf: findSettingsFiles(in: root).map(\.path))
        if let registry = game.registryPath {
            paths.append(registry)
        }
        var seen: Set<String> = []
        return paths.filter { seen.insert($0).inserted }
    }

    public static func findSettingsFiles(in root: URL) -> [URL] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir)
        if !isDir.boolValue {
            return isRecognizedSettingsFile(root) ? [root.resolvingSymlinksInPath().standardizedFileURL] : []
        }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var found: [URL] = []
        for case let fileURL as URL in enumerator {
            if enumerator.level > LibraryScanner.maxConfigSearchDepth {
                enumerator.skipDescendants()
                continue
            }
            guard isRecognizedSettingsFile(fileURL) else { continue }
            found.append(fileURL.resolvingSymlinksInPath().standardizedFileURL)
            if found.count >= maxSettingsFilesPerGame { break }
        }
        return found.sorted { $0.path < $1.path }
    }

    public static func isRecognizedSettingsFile(_ url: URL) -> Bool {
        if LibraryScanner.isMASContainerPath(url.path) { return false }
        if GameCatalog.shouldSkipSettingsPath(url.path) { return false }
        let name = url.lastPathComponent.lowercased()
        if recognizedFilenames.contains(name) { return true }
        if name.hasPrefix("videoconfig") && name.hasSuffix(".cfg") { return true }
        let ext = url.pathExtension.lowercased()
        let gameyPath = looksLikeGameLocation(url.path)
        guard gameyPath else { return false }
        return ["xml", "cfg", "json", "ini", "mxml", "lsx", "reg", "conf"].contains(ext)
            && (name.contains("setting") || name.contains("config") || name.contains("graphic") || name.contains("video") || name.contains("option") || name.contains("render") || ext == "reg")
    }

    public static func looksLikeGameLocation(_ path: String) -> Bool {
        let lower = path.lowercased()
        let tokens = [
            "/my games/",
            "/steamapps/",
            "/crossover/",
            "/drive_c/",
            "/rockstar games/",
            "/larian studios/",
            "/cd projekt",
            "/hellogames/",
            "/call of duty",
            "/far cry",
            "/half-life",
            "/black ops",
            "/bo3",
            "/half-life 2",
            "/plague tale",
        ]
        return tokens.contains { lower.contains($0) }
    }

    public static func inspect(path: String, gameTitle: String, writableHint: Bool) -> LocatedGameSettings {
        let url = URL(fileURLWithPath: path)
        let mas = LibraryScanner.isMASContainerPath(path)
        do {
            let document = try GameSettingsCodec.load(from: url)
            return LocatedGameSettings(
                gameTitle: gameTitle,
                path: path,
                format: document.format,
                isWritable: writableHint && !mas && document.isReadable,
                unavailableReason: document.unavailableReason ?? (mas ? "Mac App Store game files stay read-only." : nil)
            )
        } catch {
            return LocatedGameSettings(
                gameTitle: gameTitle,
                path: path,
                format: .unknown,
                isWritable: false,
                unavailableReason: error.localizedDescription
            )
        }
    }

    public static func scanInstalledGameFolders(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [DiscoveredGame] {
        GameCatalog.deduplicated(
            GameCatalog.steamGames(home: home)
                + GameCatalog.categorizedGameApps(home: home)
                + GameCatalog.myGamesFolders(home: home)
                + GameCatalog.supportFoldersWithGameSettings(home: home)
        )
    }

    public static func rankedSettingsFiles(for game: DiscoveredGame) -> [LocatedGameSettings] {
        settingsPaths(for: game)
            .map { inspect(path: $0, gameTitle: game.title, writableHint: game.isWritable) }
            .sorted { lhs, rhs in
                graphicsScore(path: lhs.path, readable: lhs.unavailableReason == nil) > graphicsScore(path: rhs.path, readable: rhs.unavailableReason == nil)
            }
    }

    public static func preferredSettingsPath(for game: DiscoveredGame) -> String? {
        rankedSettingsFiles(for: game).first(where: { $0.unavailableReason == nil })?.path
            ?? rankedSettingsFiles(for: game).first?.path
    }

    public static func graphicsScore(path: String, readable: Bool) -> Int {
        let name = URL(fileURLWithPath: path).lastPathComponent.lowercased()
        var score = readable ? 20 : 0
        if name.contains("video") || name.contains("graphic") || name.contains("render") || name.contains("gamerprofile") {
            score += 40
        }
        if name.contains("binding") || name.contains("control") || name.contains("input") {
            score -= 25
        }
        if name == "config.cfg" { score -= 8 }
        if name.hasSuffix(".reg") { score -= 20 }
        let loweredPath = path.lowercased()
        if loweredPath.contains("preserved") || loweredPath.contains("/prefix/") {
            score -= 15
        }
        if loweredPath.contains("/my games/") { score += 10 }
        if let document = try? GameSettingsCodec.load(from: URL(fileURLWithPath: path)), document.isReadable {
            let tokens = ["motionblur", "vsync", "shadow", "texture", "fov", "fps", "msaa", "quality"]
            score += document.entries.filter { entry in
                tokens.contains { entry.key.lowercased().contains($0) }
            }.count
        }
        return score
    }
}
