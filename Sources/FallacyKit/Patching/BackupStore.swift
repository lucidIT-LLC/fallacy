import Foundation
import CryptoKit
import AppKit

public struct BackupFileRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { originalPath }
    public let originalPath: String
    public let backupFilename: String?
    public let sha256: String?
    public let byteCount: Int
    public let existedBeforePatch: Bool

    public init(
        originalPath: String,
        backupFilename: String?,
        sha256: String?,
        byteCount: Int,
        existedBeforePatch: Bool
    ) {
        self.originalPath = originalPath
        self.backupFilename = backupFilename
        self.sha256 = sha256
        self.byteCount = byteCount
        self.existedBeforePatch = existedBeforePatch
    }
}

public struct BackupSnapshot: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let gameID: String
    public let gameTitle: String
    public let createdAt: Date
    public let reason: String
    public let files: [BackupFileRecord]

    public init(
        id: String,
        gameID: String,
        gameTitle: String,
        createdAt: Date = .now,
        reason: String,
        files: [BackupFileRecord]
    ) {
        self.id = id
        self.gameID = gameID
        self.gameTitle = gameTitle
        self.createdAt = createdAt
        self.reason = reason
        self.files = files
    }
}

public struct RollbackReceipt: Codable, Sendable, Equatable {
    public let snapshotID: String
    public let restoredFileCount: Int
    public let removedNewFileCount: Int
    public let verifiedSHA256Matches: Int

    public init(
        snapshotID: String,
        restoredFileCount: Int,
        removedNewFileCount: Int,
        verifiedSHA256Matches: Int
    ) {
        self.snapshotID = snapshotID
        self.restoredFileCount = restoredFileCount
        self.removedNewFileCount = removedNewFileCount
        self.verifiedSHA256Matches = verifiedSHA256Matches
    }
}

/// Atomic SHA-256 backup and single-click rollback manager.
public struct BackupStore: Sendable {
    public let rootURL: URL
    public let fallbackRootURLs: [URL]

    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "Fallacy/Backups")
    }

    /// Pre-OSS sandboxed installs kept snapshots inside the app container.
    public static var legacySandboxedDefaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(
            path: "Library/Containers/com.lucidit.Fallacy/Data/Library/Application Support/Fallacy/Backups"
        )
    }

    public init(rootURL: URL = BackupStore.defaultURL, fallbackRootURLs: [URL] = []) {
        self.rootURL = rootURL
        let usesDefaultRoot = rootURL.standardizedFileURL == Self.defaultURL.standardizedFileURL
        if usesDefaultRoot {
            Self.migrateLegacySandboxedBackups(from: Self.legacySandboxedDefaultURL, to: rootURL)
            self.fallbackRootURLs = fallbackRootURLs.isEmpty ? [Self.legacySandboxedDefaultURL] : fallbackRootURLs
        } else {
            self.fallbackRootURLs = fallbackRootURLs
        }
    }

    /// Copies snapshot folders from a previous sandboxed vault into `destination` when missing.
    @discardableResult
    public static func migrateLegacySandboxedBackups(from legacyRoot: URL, to destination: URL) -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyRoot.path) else { return 0 }
        try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
        guard let dirs = try? fm.contentsOfDirectory(
            at: legacyRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var copied = 0
        for dir in dirs {
            let isDirectory = (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            guard isDirectory else { continue }
            let manifest = dir.appending(path: "manifest.json")
            guard fm.fileExists(atPath: manifest.path) else { continue }
            let dest = destination.appending(path: dir.lastPathComponent)
            if fm.fileExists(atPath: dest.path) { continue }
            do {
                try fm.copyItem(at: dir, to: dest)
                copied += 1
            } catch {
                continue
            }
        }
        return copied
    }

    public static func pathSafeID(_ gameID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let mapped = gameID.unicodeScalars.map { allowed.contains($0) ? Character($0) : Character("-") }
        let collapsed = String(mapped)
        return collapsed.isEmpty ? "settings" : collapsed
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(ofFile url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return sha256Hex(of: data)
    }

    /// Captures an atomic SHA-256 snapshot of `files` before patching.
    public func createSnapshot(
        gameID: String,
        gameTitle: String,
        files: [URL],
        reason: String
    ) throws -> BackupSnapshot {
        let fm = FileManager.default
        let stamp = Self.timestampID()
        let snapshotID = "\(Self.pathSafeID(gameID))-\(stamp)-\(UUID().uuidString.prefix(6).lowercased())"
        let folderURL = rootURL.appending(path: snapshotID)
        try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)

        var records: [BackupFileRecord] = []
        for (idx, fileURL) in files.enumerated() {
            let resolved = fileURL.resolvingSymlinksInPath().standardizedFileURL
            if fm.fileExists(atPath: resolved.path) {
                let data = try Data(contentsOf: resolved)
                let hash = Self.sha256Hex(of: data)
                let backupName = String(format: "%02d-%@", idx, resolved.lastPathComponent)
                try data.write(to: folderURL.appending(path: backupName), options: .atomic)
                records.append(BackupFileRecord(
                    originalPath: resolved.path,
                    backupFilename: backupName,
                    sha256: hash,
                    byteCount: data.count,
                    existedBeforePatch: true
                ))
            } else {
                records.append(BackupFileRecord(
                    originalPath: resolved.path,
                    backupFilename: nil,
                    sha256: nil,
                    byteCount: 0,
                    existedBeforePatch: false
                ))
            }
        }

        let snapshot = BackupSnapshot(
            id: snapshotID,
            gameID: gameID,
            gameTitle: gameTitle,
            createdAt: .now,
            reason: reason,
            files: records
        )
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(snapshot).write(to: folderURL.appending(path: "manifest.json"), options: .atomic)
        return snapshot
    }

    public func listSnapshots(gameID: String? = nil) -> [BackupSnapshot] {
        var seen: Set<String> = []
        var list: [BackupSnapshot] = []
        for root in snapshotRoots() {
            for snap in Self.decodeSnapshots(in: root) {
                if let gameID, snap.gameID != gameID { continue }
                if seen.insert(snap.id).inserted {
                    list.append(snap)
                }
            }
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    /// Atomically restores every file in `snapshotID` and verifies byte-for-byte SHA-256 identity.
    public func rollback(snapshotID: String, bookmarks: LibraryRootStore? = nil) throws -> RollbackReceipt {
        let fm = FileManager.default
        guard let folderURL = snapshotFolder(for: snapshotID) else {
            throw FallacyError.unreadable("Snapshot manifest not found: \(snapshotID)")
        }
        let manifestURL = folderURL.appending(path: "manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL) else {
            throw FallacyError.unreadable("Snapshot manifest not found: \(snapshotID)")
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let snapshot = try dec.decode(BackupSnapshot.self, from: manifestData)

        var restored = 0
        var removed = 0
        var verified = 0

        for record in snapshot.files {
            let destURL = URL(fileURLWithPath: record.originalPath)
            let perform: () throws -> Void = {
                if record.existedBeforePatch {
                    guard let backupName = record.backupFilename else {
                        throw FallacyError.unreadable("Missing backup file reference for \(record.originalPath)")
                    }
                    let backupURL = folderURL.appending(path: backupName)
                    let backupData = try Data(contentsOf: backupURL)
                    let actualBackupHash = Self.sha256Hex(of: backupData)
                    if let expected = record.sha256, actualBackupHash != expected {
                        throw FallacyError.unreadable("Backup SHA-256 mismatch for \(backupName).")
                    }
                    try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try backupData.write(to: destURL, options: .atomic)
                    let restoredHash = try Self.sha256Hex(ofFile: destURL)
                    guard restoredHash == record.sha256 else {
                        throw FallacyError.unreadable("Post-restore SHA-256 verification failed for \(destURL.lastPathComponent).")
                    }
                    restored += 1
                    verified += 1
                } else {
                    if fm.fileExists(atPath: destURL.path) {
                        try fm.removeItem(at: destURL)
                        removed += 1
                    }
                }
            }

            if let bookmarks {
                try bookmarks.withAccessSync(destURL, perform)
            } else {
                try perform()
            }
        }

        return RollbackReceipt(
            snapshotID: snapshotID,
            restoredFileCount: restored,
            removedNewFileCount: removed,
            verifiedSHA256Matches: verified
        )
    }

    /// Safely moves stale RDR2 DX12 pipeline cache files (`sga_win32_60_final_init.*`) into an archive subfolder.
    public static func archiveStaleDX12Caches(in settingsDirectory: URL) throws -> [URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: settingsDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let stale = items.filter { $0.lastPathComponent.hasPrefix("sga_win32_60_final_init.") }
        guard !stale.isEmpty else { return [] }

        let archiveDir = settingsDirectory.appending(path: "fallacy-archived-dx12-cache-\(timestampID())")
        try fm.createDirectory(at: archiveDir, withIntermediateDirectories: true)

        var moved: [URL] = []
        for file in stale {
            let dest = archiveDir.appending(path: file.lastPathComponent)
            try fm.moveItem(at: file, to: dest)
            moved.append(dest)
        }
        return moved
    }

    private func snapshotRoots() -> [URL] {
        var roots = [rootURL]
        for fallback in fallbackRootURLs {
            if fallback.standardizedFileURL != rootURL.standardizedFileURL {
                roots.append(fallback)
            }
        }
        return roots
    }

    private func snapshotFolder(for snapshotID: String) -> URL? {
        let fm = FileManager.default
        for root in snapshotRoots() {
            let folder = root.appending(path: snapshotID)
            if fm.fileExists(atPath: folder.appending(path: "manifest.json").path) {
                return folder
            }
        }
        return nil
    }

    private static func decodeSnapshots(in root: URL) -> [BackupSnapshot] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        var list: [BackupSnapshot] = []
        for dir in dirs {
            let manifestURL = dir.appending(path: "manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let snap = try? dec.decode(BackupSnapshot.self, from: data) else { continue }
            list.append(snap)
        }
        return list
    }

    private static func timestampID() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd-HHmmss"
        return df.string(from: .now)
    }
}

/// Non-invasive check warning before writing to configs of a running game or Wine prefix.
public enum ProcessGuard {
    public static func runningMatchingApplications(keywords: [String]) -> [String] {
        let lowerKeywords = keywords.map { $0.lowercased() }.filter { !$0.isEmpty }
        guard !lowerKeywords.isEmpty else { return [] }
        return NSWorkspace.shared.runningApplications.compactMap { app in
            let name = app.localizedName ?? app.bundleIdentifier ?? ""
            let lower = name.lowercased()
            return lowerKeywords.contains(where: { lower.contains($0) }) ? name : nil
        }
    }
}
