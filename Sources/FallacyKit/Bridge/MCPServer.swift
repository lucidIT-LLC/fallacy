import Foundation

/// Zero-dependency JSON-RPC 2.0 MCP server over newline-delimited stdio.
/// Served identically by `Fallacy.app/Contents/MacOS/Fallacy --mcp` and `fallacy-mcp`.
/// Typed tools only — zero arbitrary shell or subprocess execution.
public actor MCPServer {
    public static let defaultProtocolVersion = "2025-06-18"
    public let version: String
    private let bookmarks: BookmarkStore
    private let backupStore: BackupStore
    private let telemetryProvider: @Sendable () -> HardwareSnapshot

    public init(
        version: String = "0.1.0",
        bookmarks: BookmarkStore = BookmarkStore(),
        backupStore: BackupStore = BackupStore(),
        telemetryProvider: @escaping @Sendable () -> HardwareSnapshot = { HardwareProbe.capture() }
    ) {
        self.version = version
        self.bookmarks = bookmarks
        self.backupStore = backupStore
        self.telemetryProvider = telemetryProvider
    }

    public struct ToolSpec: Sendable, Equatable {
        public let name: String
        public let accessMode: String
        public let description: String
        public let schema: String

        public init(name: String, accessMode: String, description: String, schema: String) {
            self.name = name
            self.accessMode = accessMode
            self.description = description
            self.schema = schema
        }
    }

    public static let tools: [ToolSpec] = [
        ToolSpec(
            name: "hardware_snapshot",
            accessMode: "Read",
            description: "Returns Apple Silicon SoC, CPU/GPU core counts, unified RAM, Metal 4/MetalFX support, live CoreGraphics + read-only IOKit EDID peak/avg luminance nits, VRR, HDR10, paired GameController/HID status, and OS28 fleet audit summary.",
            schema: #"{"type":"object","properties":{"include_bookmarked_os28":{"type":"boolean","description":"Include live Mach-O OS28 audit across default and extra library folders (default true)."}}}"#
        ),
        ToolSpec(
            name: "library_scan",
            accessMode: "Read",
            description: "Lists discovered native Mac games, CrossOver bottles, and standalone Wine/Hadron prefixes inside default and extra library folders (or a specific covered path), honestly marking Mac App Store sandboxed containers as read-only.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Optional absolute path inside a default or extra Fallacy library folder."}}}"#
        ),
        ToolSpec(
            name: "rosetta_audit",
            accessMode: "Read",
            description: "Runs Fallacy's pure-Swift Mach-O header parser (MH_MAGIC_64 / FAT) on a library .app bundle, bottle, or folder (or self-checks Fallacy when no path is given) to report macOS 28 Zero-Rosetta readiness and exact x86_64-only paths.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Optional absolute path inside a default or extra Fallacy library folder."}}}"#
        ),
        ToolSpec(
            name: "game_inspect",
            accessMode: "Read",
            description: "Reads parsed game config contents, Wine winebus / cxbottle.conf posture, and bounded tails of relevant logs (kcd.log, launch.log, socialclub.log) inside a library-covered game directory or file.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Absolute path to a game config file, bottle directory, or game folder inside a default or extra Fallacy library folder."},"max_log_lines":{"type":"integer","description":"Maximum tail lines to return per log file (default 60, max 200)."}},"required":["path"]}"#
        ),
        ToolSpec(
            name: "profile_preview",
            accessMode: "Read (Dry-Run)",
            description: "Computes a schema-validated before/after unified diff, 'The Why' rationale, and engine-guardrail check for a curated profile (rdr2, kcd1, bg3-mac, cyberpunk-mac, nms-mac) without modifying disk.",
            schema: #"{"type":"object","properties":{"profile_id":{"type":"string","enum":["rdr2","kcd1","bg3-mac","cyberpunk-mac","nms-mac"],"description":"Curated Fallacy profile identifier."},"preset_name":{"type":"string","description":"Optional preset name or ID to stage before diffing."},"overrides":{"type":"object","additionalProperties":{"type":"string"},"description":"Optional knob ID -> value overrides to validate and preview."},"config_path":{"type":"string","description":"Optional library-covered path to an existing config file to diff against."}},"required":["profile_id"]}"#
        ),
        ToolSpec(
            name: "profile_apply",
            accessMode: "Write (Guarded)",
            description: "Runs ProcessGuard, validates all engine guardrails, creates an atomic SHA-256 BackupStore snapshot, applies a curated profile patch to a library-covered writable config file, verifies post-write syntax, and returns the backup ID and diff receipt.",
            schema: #"{"type":"object","properties":{"profile_id":{"type":"string","enum":["rdr2","kcd1","bg3-mac","cyberpunk-mac","nms-mac"],"description":"Curated Fallacy profile identifier."},"config_path":{"type":"string","description":"Absolute path to the writable target config file inside a default or extra Fallacy library folder."},"preset_name":{"type":"string","description":"Optional preset name or ID to apply."},"overrides":{"type":"object","additionalProperties":{"type":"string"},"description":"Optional knob ID -> value overrides to validate before applying."},"reason":{"type":"string","description":"Optional human-readable snapshot reason."}},"required":["profile_id","config_path"]}"#
        ),
        ToolSpec(
            name: "backup_list",
            accessMode: "Read",
            description: "Lists timestamped SHA-256 rollback snapshots in Fallacy's BackupStore, optionally filtered by game_id.",
            schema: #"{"type":"object","properties":{"game_id":{"type":"string","description":"Optional game or profile ID filter (e.g. rdr2, kcd1)."}}}"#
        ),
        ToolSpec(
            name: "backup_rollback",
            accessMode: "Write",
            description: "Atomically restores a chosen BackupStore snapshot by snapshot_id and verifies byte-for-byte SHA-256 integrity on every restored file.",
            schema: #"{"type":"object","properties":{"snapshot_id":{"type":"string","description":"Exact BackupSnapshot ID returned by backup_list or profile_apply."}},"required":["snapshot_id"]}"#
        ),
        ToolSpec(
            name: "settings_locate",
            accessMode: "Read",
            description: "Finds readable game settings files for installed games, including titles outside the five curated profiles. Binary or encrypted files are reported plainly.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Optional game folder or settings file. Omit to scan default and extra library folders."}}}"#
        ),
        ToolSpec(
            name: "settings_read",
            accessMode: "Read",
            description: "Reads recognized keys and current values from one game settings file. Does not write.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Absolute path to a recognized game settings file."}},"required":["path"]}"#
        ),
        ToolSpec(
            name: "settings_preview",
            accessMode: "Read (Dry-Run)",
            description: "Validates proposed key/value changes against existing keys, types, and ranges, then returns a plain-language preview and diff without writing.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Absolute path to a recognized game settings file."},"updates":{"type":"object","additionalProperties":{"type":"string"},"description":"Existing setting key -> proposed value."},"profile_id":{"type":"string","description":"Optional curated profile ID used as extra guidance."}},"required":["path","updates"]}"#
        ),
        ToolSpec(
            name: "settings_apply",
            accessMode: "Write (Guarded)",
            description: "Applies validated changes to one recognized game settings file after a SHA-256 backup. Refuses unknown keys, binary files, Mac App Store containers, and any path that is not a game settings file.",
            schema: #"{"type":"object","properties":{"path":{"type":"string","description":"Absolute path to a writable recognized game settings file."},"updates":{"type":"object","additionalProperties":{"type":"string"},"description":"Existing setting key -> proposed value."},"profile_id":{"type":"string","description":"Optional curated profile ID used as extra guidance."},"game_title":{"type":"string","description":"Optional game title for the backup and ProcessGuard."},"reason":{"type":"string","description":"Optional human-readable snapshot reason."}},"required":["path","updates"]}"#
        ),
    ]

    /// Handles one newline-delimited JSON-RPC 2.0 line. Returns `nil` for notifications.
    public func handle(line: String) async -> String? {
        guard let data = line.data(using: .utf8),
              let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.error(id: nil, code: -32700, message: "Parse error")
        }
        let id = msg["id"]
        guard let method = msg["method"] as? String else {
            return Self.error(id: id, code: -32600, message: "Invalid request")
        }
        let params = msg["params"] as? [String: Any] ?? [:]
        if id == nil { return nil }

        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? Self.defaultProtocolVersion
            return Self.result(id: id, [
                "protocolVersion": requested,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": [
                    "name": "Fallacy",
                    "title": "Fallacy™ — Game Tuner for Apple Silicon",
                    "version": version,
                ],
                "instructions": "Fallacy provides typed tools for live Apple Silicon & IOKit EDID telemetry, pure-Swift Mach-O OS28 Zero-Rosetta auditing, curated profile patching, any-game settings locate/read/preview/apply with atomic SHA-256 rollback, and Was HOSS diagnostics. Writes stay limited to recognized game settings files. Zero arbitrary shell execution.",
            ])

        case "ping":
            return Self.result(id: id, [:])

        case "tools/list":
            let list: [[String: Any]] = Self.tools.map { t in
                let schema = (try? JSONSerialization.jsonObject(with: Data(t.schema.utf8))) ?? [:]
                return ["name": t.name, "description": t.description, "inputSchema": schema]
            }
            return Self.result(id: id, ["tools": list])

        case "tools/call":
            guard let name = params["name"] as? String else {
                return Self.error(id: id, code: -32602, message: "Missing tool name")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            guard Self.tools.contains(where: { $0.name == name }) else {
                return Self.error(id: id, code: -32602, message: "Unknown tool: \(name)")
            }
            do {
                let text = try call(name, args)
                return Self.result(id: id, [
                    "content": [["type": "text", "text": text]],
                    "isError": false,
                ])
            } catch {
                return Self.result(id: id, [
                    "content": [["type": "text", "text": error.localizedDescription]],
                    "isError": true,
                ])
            }

        default:
            return Self.error(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tool Dispatch (typed tools only)

    private func call(_ name: String, _ args: [String: Any]) throws -> String {
        switch name {
        case "hardware_snapshot":
            let includeOS28 = args["include_bookmarked_os28"] as? Bool ?? true
            let snapshot: HardwareSnapshot = includeOS28
                ? telemetryProvider()
                : HardwareProbe.capture(bookmarks: bookmarks, includeBookmarkedOS28Audit: false)
            return try encode(snapshot)

        case "library_scan":
            if let rawPath = args["path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let targetURL = try resolveScopedURL(rawPath)
                let games = bookmarks.withAccessSync(targetURL) {
                    LibraryScanner.scan(rootURL: targetURL)
                }
                return try encode(games)
            } else {
                let games = LibraryScanner.scanLibraries(bookmarks)
                return try encode(games)
            }

        case "rosetta_audit":
            if let rawPath = args["path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let targetURL = try resolveScopedURL(rawPath)
                let reports = bookmarks.withAccessSync(targetURL) {
                    MachOAuditor.scanDirectoryForAppBundles(at: targetURL, maxDepth: 2)
                }
                return try encode(reports)
            } else {
                let selfReport = MachOAuditor.auditAppBundle(at: Bundle.main.bundleURL)
                return try encode([selfReport])
            }

        case "game_inspect":
            guard let rawPath = args["path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw FallacyError.invalidInput("Missing required 'path' argument.")
            }
            let targetURL = try resolveScopedURL(rawPath)
            let maxLogLines = min(max(args["max_log_lines"] as? Int ?? 60, 10), 200)
            let payload = try bookmarks.withAccessSync(targetURL) {
                try Self.inspectGamePath(targetURL, maxLogLines: maxLogLines)
            }
            return try encode(payload)

        case "profile_preview":
            let (profile, snapshot) = try resolveConfiguredProfile(from: args)
            let validation = ProfileValidator.validate(profile, unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB)

            var diffLines = profile.pendingDiffLines
            var sourcePath: String? = nil
            if let rawPath = args["config_path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let targetURL = try resolveScopedURL(rawPath)
                sourcePath = targetURL.path
                if validation.isValid {
                    let existing = bookmarks.withAccessSync(targetURL) {
                        (try? String(contentsOf: targetURL, encoding: .utf8)) ?? ""
                    }
                    let previewed = try ProfileApplier.preview(profile: profile, existingText: existing)
                    diffLines = previewed.diffLines
                }
            }

            let response = ProfilePreviewPayload(
                profileID: profile.id,
                profileTitle: profile.title,
                configFileName: profile.configFileName,
                configFormat: profile.configFormat,
                sourcePath: sourcePath,
                isValid: validation.isValid,
                errors: validation.errors,
                warnings: validation.warnings,
                stagedKnobCount: profile.modifiedKnobs.count,
                whySummary: profile.modifiedKnobs.map {
                    ProfileWhyItem(knobID: $0.id, title: $0.title, configKey: $0.configKey, value: $0.currentValue, why: $0.why, guardNote: $0.guardNote)
                },
                diffLines: diffLines.map { ($0.kind == .removed ? "- " : ($0.kind == .added ? "+ " : "  ")) + $0.text }
            )
            return try encode(response)

        case "profile_apply":
            guard let rawPath = args["config_path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw FallacyError.invalidInput("Missing required 'config_path' argument.")
            }
            let targetURL = try resolveScopedURL(rawPath)
            if LibraryScanner.isMASContainerPath(targetURL.path) {
                throw FallacyError.sandboxDenied(
                    "Refused write to Mac App Store sandboxed container path '\(targetURL.path)'. MAS game configs are strictly read-only."
                )
            }
            let (profile, snapshot) = try resolveConfiguredProfile(from: args)
            let validation = ProfileValidator.validate(profile, unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB)
            guard validation.isValid else {
                throw ProfileRecipeError.validationFailed(validation.errors)
            }

            // Guard against writing while the game process is actively running.
            let running = ProcessGuard.runningMatchingApplications(keywords: [profile.title, profile.shortTitle])
            if let activeApp = running.first {
                throw FallacyError.invalidInput(
                    "ProcessGuard blocked write: '\(activeApp)' appears to be running. Quit the game before applying config changes."
                )
            }

            let reason = (args["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let applied = try ProfileApplier.apply(
                profile: profile,
                to: targetURL,
                backupStore: backupStore,
                bookmarks: bookmarks,
                reason: (reason?.isEmpty == false) ? reason : "MCP profile_apply (\(profile.id))"
            )

            let receipt = ProfileApplyReceiptPayload(
                profileID: profile.id,
                profileTitle: profile.title,
                targetPath: targetURL.path,
                snapshotID: applied.snapshot.id,
                diffLineCount: applied.diffLines.count,
                diffLines: applied.diffLines.map { ($0.kind == .removed ? "- " : ($0.kind == .added ? "+ " : "  ")) + $0.text }
            )
            return try encode(receipt)

        case "backup_list":
            let filterGameID = (args["game_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let all = backupStore.listSnapshots()
            let filtered: [BackupSnapshot]
            if let filterGameID, !filterGameID.isEmpty {
                filtered = all.filter { $0.gameID == filterGameID }
            } else {
                filtered = all
            }
            return try encode(filtered)

        case "backup_rollback":
            guard let snapID = args["snapshot_id"] as? String, !snapID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw FallacyError.invalidInput("Missing required 'snapshot_id' argument.")
            }
            if let snap = backupStore.listSnapshots().first(where: { $0.id == snapID }) {
                for file in snap.files {
                    let u = URL(fileURLWithPath: file.originalPath)
                    let recognized = GameSettingsLocator.isRecognizedSettingsFile(u)
                    let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
                    let underHome = u.standardizedFileURL.path.hasPrefix(home + "/")
                    if !bookmarks.covers(u) && !(recognized && underHome) {
                        throw FallacyError.sandboxDenied(
                            "Refused rollback of '\(file.originalPath)'. Add its parent folder as an extra library folder first."
                        )
                    }
                }
            }
            let receipt = try backupStore.rollback(snapshotID: snapID, bookmarks: bookmarks)
            return try encode(receipt)

        case "settings_locate":
            if let rawPath = args["path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let targetURL = try resolveSettingsAccessURL(rawPath, requireRecognizedFile: false)
                let located = bookmarks.withAccessSync(targetURL) {
                    locateSettings(at: targetURL)
                }
                return try encode(located)
            }
            return try encode(GameSettingsLocator.locate(roots: bookmarks))

        case "settings_read":
            guard let rawPath = args["path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw FallacyError.invalidInput("Missing required 'path' argument.")
            }
            let targetURL = try resolveSettingsAccessURL(rawPath, requireRecognizedFile: true)
            let document = try bookmarks.withAccessSync(targetURL) {
                try GameSettingsCodec.load(from: targetURL)
            }
            let payload = SettingsReadPayload(
                path: targetURL.path,
                format: document.format.rawValue,
                readable: document.isReadable,
                unavailableReason: document.unavailableReason,
                settings: document.entries
            )
            return try encode(payload)

        case "settings_preview":
            let (document, profile, snapshot) = try loadSettingsDocument(from: args)
            let updates = stringMap(args["updates"])
            let preview = try GameSettingsApplier.preview(
                document: document,
                updates: updates,
                profile: profile,
                unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB
            )
            let payload = SettingsPreviewPayload(
                path: document.url.path,
                summary: preview.plainLanguage.joined(separator: " "),
                changes: preview.report.accepted,
                warnings: preview.report.warnings,
                diffLines: preview.diffLines.map { ($0.kind == .removed ? "- " : ($0.kind == .added ? "+ " : "  ")) + $0.text }
            )
            return try encode(payload)

        case "settings_apply":
            let (document, profile, snapshot) = try loadSettingsDocument(from: args)
            if LibraryScanner.isMASContainerPath(document.url.path) {
                throw FallacyError.sandboxDenied(
                    "Refused write to Mac App Store sandboxed container path '\(document.url.path)'. MAS game configs are strictly read-only."
                )
            }
            let updates = stringMap(args["updates"])
            let title = (args["game_title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let gameTitle = (title?.isEmpty == false) ? title! : document.url.deletingLastPathComponent().lastPathComponent
            let reason = (args["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let applied = try GameSettingsApplier.apply(
                document: document,
                updates: updates,
                gameID: profile?.id ?? "settings",
                gameTitle: gameTitle,
                backupStore: backupStore,
                bookmarks: bookmarks,
                profile: profile,
                unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB,
                reason: (reason?.isEmpty == false) ? reason : "MCP settings_apply"
            )
            let receipt = SettingsApplyReceiptPayload(
                path: document.url.path,
                snapshotID: applied.snapshot.id,
                changes: applied.changes,
                diffLines: applied.diffLines.map { ($0.kind == .removed ? "- " : ($0.kind == .added ? "+ " : "  ")) + $0.text }
            )
            return try encode(receipt)

        default:
            throw FallacyError.invalidInput("Unknown tool: \(name)")
        }
    }

    // MARK: - Helpers

    private func resolveScopedURL(_ rawPath: String) throws -> URL {
        let expanded = (rawPath as NSString).expandingTildeInPath
        let targetURL = URL(fileURLWithPath: expanded)
        if !bookmarks.covers(targetURL) {
            throw FallacyError.sandboxDenied(
                "Refused access to '\(targetURL.path)'. That path is outside Fallacy's default and extra library folders."
            )
        }
        return targetURL
    }

    private func resolveSettingsAccessURL(_ rawPath: String, requireRecognizedFile: Bool) throws -> URL {
        let expanded = (rawPath as NSString).expandingTildeInPath
        let targetURL = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL
        if LibraryScanner.isMASContainerPath(targetURL.path) {
            throw FallacyError.sandboxDenied(
                "Refused access to '\(targetURL.path)'. Mac App Store game configs stay read-only."
            )
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let underHome = targetURL.path == home || targetURL.path.hasPrefix(home + "/")
        let covered = bookmarks.covers(targetURL)
        guard covered || underHome else {
            throw FallacyError.sandboxDenied(
                "Refused access to '\(targetURL.path)'. Fallacy only opens game settings files in library folders or the current user home."
            )
        }
        if requireRecognizedFile {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir), !isDir.boolValue else {
                throw FallacyError.invalidInput("settings tools need a settings file path, not a folder.")
            }
            guard GameSettingsLocator.isRecognizedSettingsFile(targetURL) else {
                throw FallacyError.sandboxDenied(
                    "Refused '\(targetURL.path)'. Fallacy only reads and writes recognized game settings files."
                )
            }
        }
        return targetURL
    }

    private func locateSettings(at url: URL) -> [LocatedGameSettings] {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if !isDir.boolValue {
            return [GameSettingsLocator.inspect(path: url.path, gameTitle: url.deletingLastPathComponent().lastPathComponent, writableHint: true)]
        }
        return GameSettingsLocator.findSettingsFiles(in: url).map {
            GameSettingsLocator.inspect(path: $0.path, gameTitle: url.lastPathComponent, writableHint: true)
        }
    }

    private func loadSettingsDocument(from args: [String: Any]) throws -> (GameSettingsDocument, GameTuningProfile?, HardwareSnapshot) {
        guard let rawPath = args["path"] as? String, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FallacyError.invalidInput("Missing required 'path' argument.")
        }
        let targetURL = try resolveSettingsAccessURL(rawPath, requireRecognizedFile: true)
        let document = try GameSettingsCodec.load(from: targetURL)
        let snapshot = HardwareProbe.capture(bookmarks: bookmarks, includeBookmarkedOS28Audit: false)
        var profile: GameTuningProfile?
        if let profileID = (args["profile_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !profileID.isEmpty {
            profile = WorkbenchCatalog.profiles(for: snapshot).first(where: { $0.id == profileID })
        }
        return (document, profile, snapshot)
    }

    private func stringMap(_ raw: Any?) -> [String: String] {
        guard let dict = raw as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (key, value) in dict {
            out[key] = String(describing: value)
        }
        return out
    }

    private func resolveConfiguredProfile(from args: [String: Any]) throws -> (GameTuningProfile, HardwareSnapshot) {
        guard let profileID = args["profile_id"] as? String, !profileID.isEmpty else {
            throw FallacyError.invalidInput("Missing required 'profile_id' argument.")
        }
        let snapshot = HardwareProbe.capture(bookmarks: bookmarks, includeBookmarkedOS28Audit: false)
        guard var profile = WorkbenchCatalog.profiles(for: snapshot).first(where: { $0.id == profileID }) else {
            throw FallacyError.invalidInput("Unknown profile_id '\(profileID)'. Expected one of: rdr2, kcd1, bg3-mac, cyberpunk-mac, nms-mac.")
        }
        if let presetQuery = (args["preset_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !presetQuery.isEmpty,
           let preset = profile.presets.first(where: {
               $0.id.caseInsensitiveCompare(presetQuery) == .orderedSame
               || $0.name.caseInsensitiveCompare(presetQuery) == .orderedSame
           }) {
            profile.apply(preset: preset)
        }
        if let overrides = args["overrides"] as? [String: String] {
            for (knobID, val) in overrides {
                if let idx = profile.knobs.firstIndex(where: { $0.id == knobID || $0.configKey == knobID }) {
                    profile.knobs[idx].currentValue = val
                }
            }
        }
        return (profile, snapshot)
    }

    private static func inspectGamePath(_ url: URL, maxLogLines: Int) throws -> GameInspectPayload {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw FallacyError.unreadable("Path does not exist: \(url.path)")
        }

        let isMASReadOnly = LibraryScanner.isMASContainerPath(url.path)
        var configExcerpt: String? = nil
        var winebusSummary: String? = nil
        var bottleConfExcerpt: String? = nil
        var logTails: [String: [String]] = [:]

        if !isDir.boolValue {
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                configExcerpt = String(text.prefix(12_000))
            }
            return GameInspectPayload(
                inspectedPath: url.path,
                isWritable: !isMASReadOnly,
                configExcerpt: configExcerpt,
                winebusSummary: nil,
                bottleConfExcerpt: nil,
                logTails: [:]
            )
        }

        // Directory inspection: locate known configs, Wine system.reg winebus section, cxbottle.conf, and key logs.
        let knownConfigs = Array(GameSettingsLocator.recognizedFilenames)
        let knownLogs = ["kcd.log", "launch.log", "socialclub.log", "launcher.log"]

        let resolvedRoot = url.resolvingSymlinksInPath().standardizedFileURL
        if let enumerator = fm.enumerator(
            at: resolvedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) {
            let baseComponents = resolvedRoot.pathComponents.count
            for case let itemURL as URL in enumerator {
                let depth = itemURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents.count - baseComponents
                if depth > 10 {
                    enumerator.skipDescendants()
                    continue
                }
                let fileName = itemURL.lastPathComponent
                if configExcerpt == nil, knownConfigs.contains(where: { $0.caseInsensitiveCompare(fileName) == .orderedSame }) || GameSettingsLocator.isRecognizedSettingsFile(itemURL) {
                    if let text = try? String(contentsOf: itemURL, encoding: .utf8) {
                        configExcerpt = "// \(itemURL.path)\n" + String(text.prefix(12_000))
                    }
                } else if bottleConfExcerpt == nil, fileName.caseInsensitiveCompare("cxbottle.conf") == .orderedSame {
                    if let text = try? String(contentsOf: itemURL, encoding: .utf8) {
                        bottleConfExcerpt = String(text.prefix(4_000))
                    }
                } else if winebusSummary == nil, fileName.caseInsensitiveCompare("system.reg") == .orderedSame {
                    if let text = try? String(contentsOf: itemURL, encoding: .utf8) {
                        winebusSummary = extractWinebusSection(from: text)
                    }
                } else if knownLogs.contains(where: { $0.caseInsensitiveCompare(fileName) == .orderedSame }) {
                    if let text = try? String(contentsOf: itemURL, encoding: .utf8) {
                        let lines = text.components(separatedBy: .newlines)
                        logTails[fileName] = Array(lines.suffix(maxLogLines))
                    }
                }
            }
        }

        return GameInspectPayload(
            inspectedPath: url.path,
            isWritable: !isMASReadOnly,
            configExcerpt: configExcerpt,
            winebusSummary: winebusSummary,
            bottleConfExcerpt: bottleConfExcerpt,
            logTails: logTails
        )
    }

    private static func extractWinebusSection(from systemReg: String) -> String {
        let lines = systemReg.components(separatedBy: .newlines)
        var capturing = false
        var captured: [String] = []
        for line in lines {
            if line.hasPrefix("[") {
                if capturing { break }
                if line.lowercased().contains("services\\\\winebus]") {
                    capturing = true
                    captured.append(line)
                }
            } else if capturing {
                captured.append(line)
                if captured.count >= 25 { break }
            }
        }
        return captured.isEmpty ? "Services\\winebus section not present in system.reg" : captured.joined(separator: "\n")
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        return String(decoding: try enc.encode(value), as: UTF8.self)
    }

    static func result(id: Any?, _ result: [String: Any]) -> String {
        serialize(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    static func error(id: Any?, code: Int, message: String) -> String {
        serialize(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    static func serialize(_ obj: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else {
            return "{}"
        }
        return String(decoding: d, as: UTF8.self)
    }
}

// MARK: - Typed MCP Response Payloads

public struct GameInspectPayload: Codable, Sendable, Equatable {
    public let inspectedPath: String
    public let isWritable: Bool
    public let configExcerpt: String?
    public let winebusSummary: String?
    public let bottleConfExcerpt: String?
    public let logTails: [String: [String]]
}

public struct ProfileWhyItem: Codable, Sendable, Equatable {
    public let knobID: String
    public let title: String
    public let configKey: String
    public let value: String
    public let why: String
    public let guardNote: String?
}

public struct ProfilePreviewPayload: Codable, Sendable, Equatable {
    public let profileID: String
    public let profileTitle: String
    public let configFileName: String
    public let configFormat: String
    public let sourcePath: String?
    public let isValid: Bool
    public let errors: [ProfileValidationIssue]
    public let warnings: [ProfileValidationIssue]
    public let stagedKnobCount: Int
    public let whySummary: [ProfileWhyItem]
    public let diffLines: [String]
}

public struct ProfileApplyReceiptPayload: Codable, Sendable, Equatable {
    public let profileID: String
    public let profileTitle: String
    public let targetPath: String
    public let snapshotID: String
    public let diffLineCount: Int
    public let diffLines: [String]
}

public struct SettingsReadPayload: Codable, Sendable, Equatable {
    public let path: String
    public let format: String
    public let readable: Bool
    public let unavailableReason: String?
    public let settings: [GameSettingsEntry]
}

public struct SettingsPreviewPayload: Codable, Sendable, Equatable {
    public let path: String
    public let summary: String
    public let changes: [GameSettingsChange]
    public let warnings: [ProfileValidationIssue]
    public let diffLines: [String]
}

public struct SettingsApplyReceiptPayload: Codable, Sendable, Equatable {
    public let path: String
    public let snapshotID: String
    public let changes: [GameSettingsChange]
    public let diffLines: [String]
}

public enum MCPStdioRunner {
    /// Reads newline-delimited JSON-RPC requests from stdin and writes responses to stdout.
    public static func run(
        version: String = "0.1.0",
        bookmarks: BookmarkStore = BookmarkStore(),
        backupStore: BackupStore = BackupStore()
    ) async {
        let server = MCPServer(version: version, bookmarks: bookmarks, backupStore: backupStore)
        FileHandle.standardError.write(Data("fallacy MCP server ready (stdio, \(MCPServer.tools.count) typed tools, v\(version))\n".utf8))
        while let line = readLine(strippingNewline: true) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if let reply = await server.handle(line: line) {
                FileHandle.standardOutput.write(Data((reply + "\n").utf8))
            }
        }
    }
}
