import Foundation
import Testing
@testable import FallacyKit

@Suite("Any-game settings locate, validate, chat proposals, MCP, backup, and undo")
struct ChatTuningTests {

    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fallacy-chat-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private let bo3INI = """
    //Frame rate cap (0 for none)
    MaxFPS = "73" // 0 to 1000

    //Horizontal field of view in degrees assuming 16:9 aspect ratio
    FOV = "100" // 65 to 120

    //Toggle framerate smoothing
    SmoothFramerate = "0" // 0 or 1

    //Per-object motion blur
    MotionBlur = "Auto" //  Off, Auto, or On

    """

    @Test("Locator finds readable INI settings outside the five curated profiles")
    func locatesUncuratedINI() throws {
        let tmp = try makeTempDir("locate")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let gameDir = tmp.appending(path: "Call of Duty Black Ops III/players")
        try FileManager.default.createDirectory(at: gameDir, withIntermediateDirectories: true)
        let config = gameDir.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)

        let found = GameSettingsLocator.findSettingsFiles(in: tmp)
        #expect(found.contains(where: { $0.lastPathComponent == "config.ini" }))

        let document = try GameSettingsCodec.load(from: config)
        #expect(document.isReadable)
        #expect(document.format == .ini)
        #expect(document.valuesByKey["MaxFPS"] == "73")
        #expect(document.valuesByKey["FOV"] == "100")
    }

    @Test("Binary settings files are reported plainly and never patched")
    func binarySettingsAreRejected() throws {
        let tmp = try makeTempDir("binary")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let blob = tmp.appending(path: "config.ini")
        try Data([0x00, 0x01, 0x02, 0xFF, 0x00]).write(to: blob)

        let document = try GameSettingsCodec.load(from: blob)
        #expect(!document.isReadable)
        #expect(document.format == .binary)
        #expect(document.unavailableReason?.contains("binary") == true)
        #expect(throws: GameSettingsError.self) {
            _ = try GameSettingsCodec.patch(document: document, updates: ["MaxFPS": "60"])
        }
    }

    @Test("Validator keeps existing keys, matching types, and hinted ranges")
    func validatorRejectsUnknownKeysAndOutOfRangeValues() throws {
        let tmp = try makeTempDir("validate")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: config)

        let unknown = GameSettingsValidator.validate(document: document, updates: ["NotARealKey": "1"])
        #expect(unknown.accepted.isEmpty)
        #expect(unknown.rejected.contains(where: { $0.code == "UNKNOWN_KEY" }))

        let badType = GameSettingsValidator.validate(document: document, updates: ["MaxFPS": "fast"])
        #expect(badType.rejected.contains(where: { $0.code == "TYPE_MISMATCH" }))

        let badFOV = GameSettingsValidator.validate(document: document, updates: ["FOV": "200"])
        #expect(badFOV.rejected.contains(where: { $0.severity == .error }))

        let badBlur = GameSettingsValidator.validate(document: document, updates: ["MotionBlur": "0"])
        #expect(badBlur.rejected.contains(where: { $0.code == "ENUM_HINT" }))

        let good = GameSettingsValidator.validate(document: document, updates: ["MaxFPS": "60", "SmoothFramerate": "1", "MotionBlur": "Off"])
        #expect(good.rejected.isEmpty)
        #expect(good.accepted.count == 3)
        #expect(good.accepted.contains(where: { $0.key == "MaxFPS" && $0.plainLanguage.contains("60") }))
    }

    @Test("Approved INI changes patch only existing keys and roll back to the original SHA-256")
    func applyAndUndoINI() throws {
        let tmp = try makeTempDir("apply")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)
        let originalHash = try BackupStore.sha256Hex(ofFile: config)
        let store = BackupStore(rootURL: tmp.appending(path: "Backups"))
        let document = try GameSettingsCodec.load(from: config)

        let result = try GameSettingsApplier.apply(
            document: document,
            updates: ["MaxFPS": "60"],
            gameID: "bo3",
            gameTitle: "Call of Duty Black Ops III",
            backupStore: store,
            reason: "fixture apply"
        )
        let patched = try String(contentsOf: config, encoding: .utf8)
        #expect(patched.contains("MaxFPS = \"60\""))
        #expect(patched.contains("FOV = \"100\""))
        #expect(patched.contains("// 0 to 1000"))

        let receipt = try store.rollback(snapshotID: result.snapshot.id)
        #expect(receipt.verifiedSHA256Matches == 1)
        #expect(try BackupStore.sha256Hex(ofFile: config) == originalHash)
    }

    @Test("Far Cry style XML attributes can be previewed without writing")
    func farCryXMLAttributePatch() throws {
        let tmp = try makeTempDir("fc")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let xmlURL = tmp.appending(path: "gamerprofile.xml")
        let xml = """
        <?xml version="1.0"?>
        <GamerProfile>
          <RenderProfile MotionBlur="1" FOV="100" />
        </GamerProfile>
        """
        try xml.write(to: xmlURL, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: xmlURL)
        #expect(document.valuesByKey["MotionBlur"] == "1")
        let preview = try GameSettingsApplier.preview(document: document, updates: ["MotionBlur": "0"])
        #expect(preview.patchedText.contains("MotionBlur=\"0\""))
        #expect(try String(contentsOf: xmlURL, encoding: .utf8) == xml)
    }

    @Test("Curated RDR2 guidance still rejects anisotropicFiltering 16")
    func curatedGuidanceStillGuardsRDR2() throws {
        let tmp = try makeTempDir("rdr2")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let xmlURL = tmp.appending(path: "system.xml")
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rage__fwuiSystemSettingsCollection>
          <graphics>
            <anisotropicFiltering value="2" />
          </graphics>
        </rage__fwuiSystemSettingsCollection>
        """
        try xml.write(to: xmlURL, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: xmlURL)
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profile = try #require(WorkbenchCatalog.profiles(for: snapshot).first(where: { $0.id == "rdr2" }))
        let report = GameSettingsValidator.validate(
            document: document,
            updates: ["anisotropicFiltering": "16"],
            profile: profile
        )
        #expect(report.rejected.contains(where: { $0.code == "RDR2_AF_ENUM" }))
    }

    @Test("Model proposals drop unrecognized keys before they can be applied")
    func modelProposalDropsUnknownKeys() throws {
        let tmp = try makeTempDir("proposal")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: config)
        let model = ChatTuningModelProposal(
            summary: "Cap the frame rate.",
            changes: [
                ChatTuningModelChange(key: "MaxFPS", value: "60", reason: "cap"),
                ChatTuningModelChange(key: "InventedKey", value: "1", reason: "nope"),
            ]
        )
        let proposal = ChatTuningEngine.validatedProposal(
            model: model,
            document: document,
            profile: nil,
            unifiedMemoryGB: 64
        )
        #expect(proposal.changes.map(\.key) == ["MaxFPS"])
        #expect(proposal.rawModelChanges.contains("InventedKey=1"))
    }

    @Test("Chat tuning stays unavailable when Apple Intelligence is off, without inventing a fallback model")
    func chatUnavailableWithoutAppleIntelligence() async throws {
        if WasOnDeviceModel.isAvailable { return }
        let tmp = try makeTempDir("unavailable")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: config)
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        await #expect(throws: ChatTuningError.unavailable) {
            try await ChatTuningEngine().propose(
                request: "cap fps at 60",
                document: document,
                snapshot: snapshot
            )
        }
    }

    @Test("MCP settings tools refuse arbitrary files and roll back a recognized INI")
    func mcpSettingsToolsStayLimitedToGameSettings() async throws {
        let tmp = try makeTempDir("mcp")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let bookmarks = LibraryRootStore(fileURL: tmp.appending(path: "library-roots.json"), includeDefaultRoots: false)
        try bookmarks.add(tmp)
        let backups = BackupStore(rootURL: tmp.appending(path: "Backups"))
        let config = tmp.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)
        let originalHash = try BackupStore.sha256Hex(ofFile: config)
        let server = MCPServer(version: "0.1.0-chat", bookmarks: bookmarks, backupStore: backups)

        #expect(MCPServer.tools.contains(where: { $0.name == "settings_apply" }))
        #expect(!MCPServer.tools.contains(where: { $0.name.contains("shell") }))

        func call(_ name: String, _ arguments: [String: Any], id: Int) async throws -> (Bool, String) {
            let req: [String: Any] = [
                "jsonrpc": "2.0",
                "id": id,
                "method": "tools/call",
                "params": ["name": name, "arguments": arguments],
            ]
            let line = String(decoding: try JSONSerialization.data(withJSONObject: req), as: UTF8.self)
            let raw = try #require(await server.handle(line: line))
            let obj = try #require(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
            let result = try #require(obj["result"] as? [String: Any])
            let text = try #require((result["content"] as? [[String: Any]])?.first?["text"] as? String)
            return (result["isError"] as? Bool ?? true, text)
        }

        let locate = try await call("settings_locate", ["path": tmp.path], id: 1)
        #expect(!locate.0)
        #expect(locate.1.contains("config.ini"))

        let read = try await call("settings_read", ["path": config.path], id: 2)
        #expect(!read.0)
        #expect(read.1.contains("MaxFPS"))

        let sneaky = tmp.appending(path: "notes.txt")
        try "secret".write(to: sneaky, atomically: true, encoding: .utf8)
        let refused = try await call("settings_apply", ["path": sneaky.path, "updates": ["MaxFPS": "60"]], id: 3)
        #expect(refused.0)

        let preview = try await call("settings_preview", ["path": config.path, "updates": ["MaxFPS": "60"]], id: 4)
        #expect(!preview.0)
        #expect(try BackupStore.sha256Hex(ofFile: config) == originalHash)

        let applied = try await call("settings_apply", [
            "path": config.path,
            "updates": ["MaxFPS": "60"],
            "game_title": "Call of Duty Black Ops III",
        ], id: 5)
        #expect(!applied.0)
        #expect(try String(contentsOf: config, encoding: .utf8).contains("MaxFPS = \"60\""))

        let payload = try JSONDecoder().decode(SettingsApplyReceiptPayload.self, from: Data(applied.1.utf8))
        let rolled = try await call("backup_rollback", ["snapshot_id": payload.snapshotID], id: 6)
        #expect(!rolled.0)
        #expect(try BackupStore.sha256Hex(ofFile: config) == originalHash)
    }
}
