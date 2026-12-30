import Foundation

public enum GameSettingsApplier {
    public struct Preview: Sendable, Equatable {
        public let patchedText: String
        public let diffLines: [DiffLine]
        public let report: GameSettingsValidationReport
        public let plainLanguage: [String]
    }

    public struct ApplyResult: Sendable, Equatable {
        public let snapshot: BackupSnapshot
        public let diffLines: [DiffLine]
        public let patchedText: String
        public let changes: [GameSettingsChange]
    }

    public static func preview(
        document: GameSettingsDocument,
        updates: [String: String],
        profile: GameTuningProfile? = nil,
        unifiedMemoryGB: Int = 64
    ) throws -> Preview {
        let report = GameSettingsValidator.validate(
            document: document,
            updates: updates,
            profile: profile,
            unifiedMemoryGB: unifiedMemoryGB
        )
        guard report.rejected.isEmpty else {
            throw GameSettingsError.rejected(report.rejected.map(\.message).joined(separator: " "))
        }
        guard !report.accepted.isEmpty else {
            throw GameSettingsError.rejected("No recognized settings would change.")
        }
        let acceptedUpdates = Dictionary(uniqueKeysWithValues: report.accepted.map { ($0.key, $0.toValue) })
        let patched = try GameSettingsCodec.patch(document: document, updates: acceptedUpdates)
        let reloaded = try GameSettingsCodec.load(data: Data(patched.utf8), url: document.url)
        guard reloaded.isReadable else {
            throw GameSettingsError.rejected("The patched settings file would no longer be readable text.")
        }
        return Preview(
            patchedText: patched,
            diffLines: UnifiedDiffBuilder.diff(before: document.originalText, after: patched),
            report: report,
            plainLanguage: report.accepted.map(\.plainLanguage)
        )
    }

    public static func apply(
        document: GameSettingsDocument,
        updates: [String: String],
        gameID: String,
        gameTitle: String,
        backupStore: BackupStore,
        bookmarks: LibraryRootStore? = nil,
        profile: GameTuningProfile? = nil,
        unifiedMemoryGB: Int = 64,
        reason: String? = nil
    ) throws -> ApplyResult {
        if LibraryScanner.isMASContainerPath(document.url.path) {
            throw FallacyError.sandboxDenied("Mac App Store game configs stay read-only.")
        }
        let previewed = try preview(
            document: document,
            updates: updates,
            profile: profile,
            unifiedMemoryGB: unifiedMemoryGB
        )

        let running = ProcessGuard.runningMatchingApplications(keywords: [gameTitle])
        if let active = running.first {
            throw FallacyError.invalidInput("Quit \(active) before applying settings changes.")
        }

        let work: () throws -> ApplyResult = {
            let snap = try backupStore.createSnapshot(
                gameID: gameID,
                gameTitle: gameTitle,
                files: [document.url],
                reason: reason ?? "Apply chat-tuned settings for \(gameTitle)"
            )
            try previewed.patchedText.write(to: document.url, atomically: true, encoding: .utf8)
            return ApplyResult(
                snapshot: snap,
                diffLines: previewed.diffLines,
                patchedText: previewed.patchedText,
                changes: previewed.report.accepted
            )
        }

        if let bookmarks {
            return try bookmarks.withAccessSync(document.url, work)
        }
        return try work()
    }
}
