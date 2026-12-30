import Foundation

public struct UniversalPackPreview: Sendable, Equatable {
    public let packName: String
    public let targetFile: URL
    public let isAlreadyCompliant: Bool
    public let skippedReason: String?
    public let beforeText: String
    public let afterText: String
    public let diffLines: [DiffLine]

    public init(
        packName: String,
        targetFile: URL,
        isAlreadyCompliant: Bool,
        skippedReason: String? = nil,
        beforeText: String,
        afterText: String,
        diffLines: [DiffLine]
    ) {
        self.packName = packName
        self.targetFile = targetFile
        self.isAlreadyCompliant = isAlreadyCompliant
        self.skippedReason = skippedReason
        self.beforeText = beforeText
        self.afterText = afterText
        self.diffLines = diffLines
    }
}

/// Verified universal packs for CrossOver & standalone Wine prefixes:
/// 1. Sony DualSense / DualShock 4 `Services\winebus` XInput triad.
/// 2. CrossOver `WINEMSYNC=1` & diagnostic HUD/overlay hygiene (Hadron `inproc_sync`-aware).
public enum UniversalPacks {
    public static let winebusSection = #"System\\CurrentControlSet\\Services\\winebus"#
    public static let winebusControlSetSection = #"System\\ControlSet001\\Services\\winebus"#
    public static let dualSenseTriad: [String: WineRegistryValue] = [
        "Enable SDL": .dword(1),
        "Map Controllers": .dword(1),
        "DisableHidraw": .dword(1),
    ]

    /// Wine prefixes store winebus under CurrentControlSet, ControlSet001, or both.
    /// Patch every section that is already present. If neither exists, create CurrentControlSet.
    public static func winebusSectionPaths(in reg: String) -> [String] {
        var paths: [String] = []
        if reg.contains("[\(winebusControlSetSection)]") {
            paths.append(winebusControlSetSection)
        }
        if reg.contains("[\(winebusSection)]") {
            paths.append(winebusSection)
        }
        if paths.isEmpty {
            paths.append(winebusSection)
        }
        return paths
    }

    public static func previewDualSenseWinebusPack(systemRegURL: URL) throws -> UniversalPackPreview {
        let before = (try? String(contentsOf: systemRegURL, encoding: .utf8)) ?? ""
        var after = before
        for section in winebusSectionPaths(in: before) {
            after = WineRegistryPatcher.patch(reg: after, sectionPath: section, values: dualSenseTriad)
        }
        let diff = UnifiedDiffBuilder.diff(before: before, after: after)
        return UniversalPackPreview(
            packName: "DualSense winebus XInput Triad",
            targetFile: systemRegURL,
            isAlreadyCompliant: diff.isEmpty,
            beforeText: before,
            afterText: after,
            diffLines: diff
        )
    }

    @discardableResult
    public static func applyDualSenseWinebusPack(
        systemRegURL: URL,
        gameID: String,
        gameTitle: String,
        backupStore: BackupStore = BackupStore(),
        bookmarks: LibraryRootStore? = nil
    ) throws -> (snapshot: BackupSnapshot, preview: UniversalPackPreview) {
        let run: () throws -> (BackupSnapshot, UniversalPackPreview) = {
            let preview = try previewDualSenseWinebusPack(systemRegURL: systemRegURL)
            let snap = try backupStore.createSnapshot(
                gameID: gameID,
                gameTitle: gameTitle,
                files: [systemRegURL],
                reason: preview.packName
            )
            try preview.afterText.write(to: systemRegURL, atomically: true, encoding: .utf8)
            return (snap, preview)
        }
        if let bookmarks {
            return try bookmarks.withAccessSync(systemRegURL, run)
        }
        return try run()
    }

    public static func previewCrossOverHygienePack(
        cxbottleConfURL: URL,
        isHadronInprocSync: Bool = false,
        disableDiagnosticHUDs: Bool = true
    ) throws -> UniversalPackPreview {
        let before = (try? String(contentsOf: cxbottleConfURL, encoding: .utf8)) ?? ""
        if isHadronInprocSync {
            return UniversalPackPreview(
                packName: "CrossOver WINEMSYNC & Overlay Hygiene",
                targetFile: cxbottleConfURL,
                isAlreadyCompliant: true,
                skippedReason: "Hadron runtime uses upstream Wine inproc_sync — WINEMSYNC=1 is a no-op and intentionally skipped.",
                beforeText: before,
                afterText: before,
                diffLines: []
            )
        }

        var envUpdates: [String: String] = ["WINEMSYNC": "1"]
        if disableDiagnosticHUDs {
            envUpdates["MTL_HUD_ENABLED"] = "0"
            envUpdates["DXMT_HUD"] = "0"
        }
        let after = INIPatcher.patch(
            ini: before,
            section: "EnvironmentVariables",
            updates: envUpdates,
            quotedStyle: true
        )
        let diff = UnifiedDiffBuilder.diff(before: before, after: after)
        return UniversalPackPreview(
            packName: "CrossOver WINEMSYNC & Overlay Hygiene",
            targetFile: cxbottleConfURL,
            isAlreadyCompliant: diff.isEmpty,
            beforeText: before,
            afterText: after,
            diffLines: diff
        )
    }

    @discardableResult
    public static func applyCrossOverHygienePack(
        cxbottleConfURL: URL,
        gameID: String,
        gameTitle: String,
        isHadronInprocSync: Bool = false,
        backupStore: BackupStore = BackupStore(),
        bookmarks: LibraryRootStore? = nil
    ) throws -> (snapshot: BackupSnapshot?, preview: UniversalPackPreview) {
        let run: () throws -> (BackupSnapshot?, UniversalPackPreview) = {
            let preview = try previewCrossOverHygienePack(
                cxbottleConfURL: cxbottleConfURL,
                isHadronInprocSync: isHadronInprocSync
            )
            guard !preview.isAlreadyCompliant else { return (nil, preview) }
            let snap = try backupStore.createSnapshot(
                gameID: gameID,
                gameTitle: gameTitle,
                files: [cxbottleConfURL],
                reason: preview.packName
            )
            try preview.afterText.write(to: cxbottleConfURL, atomically: true, encoding: .utf8)
            return (snap, preview)
        }
        if let bookmarks {
            return try bookmarks.withAccessSync(cxbottleConfURL, run)
        }
        return try run()
    }
}
