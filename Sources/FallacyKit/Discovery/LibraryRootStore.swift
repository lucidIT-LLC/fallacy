import Foundation

/// Persists extra game-library folders and exposes the default Mac game locations
/// Fallacy scans without App Sandbox bookmarks.
public struct LibraryRootStore: Sendable {
    public let fileURL: URL
    public let includeDefaultRoots: Bool

    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "Fallacy/library-roots.json")
    }

    public init(fileURL: URL = LibraryRootStore.defaultURL, includeDefaultRoots: Bool = true) {
        self.fileURL = fileURL
        self.includeDefaultRoots = includeDefaultRoots
    }

    public static func key(_ url: URL) -> String {
        let p = url.standardizedFileURL.path
        return p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p
    }

    /// Well-known locations for native Mac games, Steam/GOG libraries, CrossOver bottles,
    /// and standalone Wine prefixes. Missing folders are omitted.
    public static func defaultLibraryRoots(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        volumesRoot: URL = URL(fileURLWithPath: "/Volumes")
    ) -> [URL] {
        var candidates = [
            home.appending(path: "Library/Application Support/CrossOver/Bottles"),
            home.appending(path: "Library/Application Support"),
            home.appending(path: "Library/Application Support/Steam"),
            home.appending(path: "Library/Application Support/GOG.com"),
            home.appending(path: "Documents/Larian Studios"),
            home.appending(path: "Library/Application Support/CD Projekt Red"),
            home.appending(path: "Library/Application Support/HelloGames"),
            home.appending(path: "Documents/My Games"),
            home.appending(path: "Library/Application Support/Steam/steamapps/common"),
            home.appending(path: "Applications"),
            URL(fileURLWithPath: "/Applications"),
            home.appending(path: ".wine"),
            home.appending(path: ".metalsharp"),
        ]
        candidates.append(contentsOf: mountedVolumeRoots(volumesRoot: volumesRoot, fileManager: fileManager))
        var seen = Set<String>()
        return candidates.filter { url in
            let key = Self.key(url)
            return seen.insert(key).inserted && fileManager.fileExists(atPath: url.path)
        }
    }

    /// External or extra volumes that can hold Game Porting Lab, GPTK, or Wine prefixes.
    /// Boot, recovery, and Time Machine volumes are omitted.
    public static func mountedVolumeRoots(
        volumesRoot: URL = URL(fileURLWithPath: "/Volumes"),
        fileManager: FileManager = .default
    ) -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: volumesRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items.filter { url in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
            return !isSkippedVolumeName(url.lastPathComponent)
        }.sorted { $0.path < $1.path }
    }

    public static func isSkippedVolumeName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower == "macintosh hd"
            || lower == "recovery"
            || lower == "timemachine"
            || lower == "time machine"
            || lower.hasPrefix("com.apple.timemachine")
    }

    public func extraRoots() -> [String] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return ((try? JSONDecoder().decode([String].self, from: data)) ?? []).sorted()
    }

    public var extraRootPaths: [String] { extraRoots() }

    /// Default locations plus user-added extra folders.
    public var libraryRootPaths: [String] {
        var seen = Set<String>()
        var roots: [String] = []
        if includeDefaultRoots {
            for url in Self.defaultLibraryRoots() {
                let k = Self.key(url)
                if seen.insert(k).inserted { roots.append(k) }
            }
        }
        for path in extraRoots() where seen.insert(path).inserted {
            roots.append(path)
        }
        return roots
    }

    func write(_ paths: [String]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        try enc.encode(paths.sorted()).write(to: fileURL, options: .atomic)
    }

    public func add(_ url: URL) throws {
        var all = extraRoots()
        let k = Self.key(url)
        guard !all.contains(k) else { return }
        all.append(k)
        try write(all)
    }

    public func remove(_ url: URL) throws {
        var all = extraRoots()
        let k = Self.key(url)
        guard let idx = all.firstIndex(of: k) else { return }
        all.remove(at: idx)
        try write(all)
    }

    /// Returns the deepest library root that equals or contains `url`.
    public func coveringPath(for url: URL) -> String? {
        let target = Self.key(url)
        return libraryRootPaths
            .filter { target == $0 || target.hasPrefix($0 == "/" ? "/" : $0 + "/") }
            .max { $0.count < $1.count }
    }

    public func covers(_ url: URL) -> Bool {
        coveringPath(for: url) != nil
    }

    public func withAccessSync<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try body()
    }
}

/// Compatibility alias kept so patch/rollback call sites stay readable during the OSS conversion.
public typealias BookmarkStore = LibraryRootStore
