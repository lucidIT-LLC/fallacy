import Foundation
import Testing
@testable import FallacyKit

@Suite("M4 8-Tool MCP Bridge, Apple Intelligence Was Triage & HOSS Handoff")
struct M4MCPWasAndHossTests {

    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fallacy-m4-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func callTool(_ server: MCPServer, id: Int, name: String, arguments: [String: Any]) async throws -> (isError: Bool, text: String) {
        let reqObj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": "tools/call",
            "params": ["name": name, "arguments": arguments],
        ]
        let reqData = try JSONSerialization.data(withJSONObject: reqObj)
        let reqLine = String(decoding: reqData, as: UTF8.self)
        let rawReply = try #require(await server.handle(line: reqLine))
        let obj = try #require(JSONSerialization.jsonObject(with: Data(rawReply.utf8)) as? [String: Any])
        let result = try #require(obj["result"] as? [String: Any])
        let isError = result["isError"] as? Bool ?? true
        let content = try #require(result["content"] as? [[String: Any]])
        let text = try #require(content.first?["text"] as? String)
        return (isError, text)
    }

    @Test("Curated MCP tools execute cleanly end-to-end inside temp fixtures with zero raw shell tools")
    func allEightMCPToolsEndToEnd() async throws {
        let tmp = try makeTempDir("mcp")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let bookmarks = LibraryRootStore(fileURL: tmp.appending(path: "library-roots.json"), includeDefaultRoots: false)
        let backups = BackupStore(rootURL: tmp.appending(path: "Backups"))

        // Build a synthetic CrossOver RDR2 fixture inside tmp
        let bottle = tmp.appending(path: "Bottles/RDR2")
        let settingsDir = bottle.appending(path: "drive_c/users/demo/Documents/Rockstar Games/Red Dead Redemption 2/Settings")
        try FileManager.default.createDirectory(at: settingsDir, withIntermediateDirectories: true)
        try "\"WineArch\" = \"arm64\"\n".write(to: bottle.appending(path: "cxbottle.conf"), atomically: true, encoding: .utf8)
        try """
        WINE REGISTRY Version 2

        [System\\\\CurrentControlSet\\\\Services\\\\winebus] 1735249852
        "DisableHidraw"=dword:00000000
        """.write(to: bottle.appending(path: "system.reg"), atomically: true, encoding: .utf8)
        try "line1\nline2\nline3\n".write(to: bottle.appending(path: "launch.log"), atomically: true, encoding: .utf8)

        let systemXML = settingsDir.appending(path: "system.xml")
        let originalXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rage__fwuiSystemSettingsCollection>
          <graphics>
            <anisotropicFiltering value="2" />
            <msaa value="2" />
            <reflectionMSAA value="2" />
            <fxaaEnabled value="true" />
            <dlssIndex value="0" />
            <dlssQuality value="3" />
            <ssdoResolution value="kSettingLevel_Medium" />
            <hdrPeakBrightness value="300" />
          </graphics>
        </rage__fwuiSystemSettingsCollection>
        """
        try originalXML.write(to: systemXML, atomically: true, encoding: .utf8)
        let originalHash = try BackupStore.sha256Hex(ofFile: systemXML)

        try bookmarks.add(tmp)
        let server = MCPServer(version: "0.1.0-m4", bookmarks: bookmarks, backupStore: backups)

        // Curated tools remain, plus any-game settings tools. Still zero shell/exec.
        #expect(MCPServer.tools.count == 12)
        for tool in MCPServer.tools {
            #expect(!tool.name.contains("shell"))
            #expect(!tool.name.contains("exec"))
            #expect(!tool.name.contains("bash"))
        }

        // 1. hardware_snapshot
        let hw = try await callTool(server, id: 1, name: "hardware_snapshot", arguments: ["include_bookmarked_os28": false])
        #expect(!hw.isError)
        #expect(hw.text.contains("\"chipName\""))

        // 2. library_scan
        let lib = try await callTool(server, id: 2, name: "library_scan", arguments: ["path": tmp.path])
        #expect(!lib.isError)
        #expect(lib.text.contains("RDR2"))

        // 3. rosetta_audit
        let audit = try await callTool(server, id: 3, name: "rosetta_audit", arguments: [:])
        #expect(!audit.isError)

        // 4. game_inspect
        let inspect = try await callTool(server, id: 4, name: "game_inspect", arguments: ["path": bottle.path, "max_log_lines": 20])
        #expect(!inspect.isError)
        #expect(inspect.text.contains("anisotropicFiltering"))
        #expect(inspect.text.contains("winebus"))
        #expect(inspect.text.contains("launch.log"))

        // 5. profile_preview (dry-run rejects invalid AF=16 override cleanly!)
        let badPreview = try await callTool(server, id: 5, name: "profile_preview", arguments: [
            "profile_id": "rdr2",
            "overrides": ["rdr2.af": "16"],
        ])
        #expect(!badPreview.isError)
        #expect(badPreview.text.contains("\"isValid\" : false"))

        // Valid dry-run against system.xml
        let goodPreview = try await callTool(server, id: 6, name: "profile_preview", arguments: [
            "profile_id": "rdr2",
            "config_path": systemXML.path,
        ])
        #expect(!goodPreview.isError)
        #expect(goodPreview.text.contains("\"isValid\" : true"))
        #expect(try BackupStore.sha256Hex(ofFile: systemXML) == originalHash) // dry-run never touches disk

        // 6. profile_apply (writes patched XML + creates atomic SHA-256 snapshot)
        let applied = try await callTool(server, id: 7, name: "profile_apply", arguments: [
            "profile_id": "rdr2",
            "config_path": systemXML.path,
            "reason": "M4 MCP E2E test",
        ])
        #expect(!applied.isError)
        let applyReceipt = try JSONDecoder().decode(ProfileApplyReceiptPayload.self, from: Data(applied.text.utf8))
        #expect(!applyReceipt.snapshotID.isEmpty)
        let patchedOnDisk = try String(contentsOf: systemXML, encoding: .utf8)
        #expect(patchedOnDisk.contains(#"<dlssQuality value="5" />"#))
        #expect(patchedOnDisk.contains(#"<anisotropicFiltering value="4" />"#))

        // MAS container write must be refused!
        let masRefusal = try await callTool(server, id: 8, name: "profile_apply", arguments: [
            "profile_id": "rdr2",
            "config_path": "/Users/demo/Library/Containers/com.example.masgame/Data/Documents/system.xml",
        ])
        #expect(masRefusal.isError)
        #expect(masRefusal.text.contains("read-only") || masRefusal.text.contains("outside") || masRefusal.text.contains("Refused"))

        // 7. backup_list
        let list = try await callTool(server, id: 9, name: "backup_list", arguments: ["game_id": "rdr2"])
        #expect(!list.isError)
        #expect(list.text.contains(applyReceipt.snapshotID))

        // 8. backup_rollback (restores exact original SHA-256)
        let rolled = try await callTool(server, id: 10, name: "backup_rollback", arguments: ["snapshot_id": applyReceipt.snapshotID])
        #expect(!rolled.isError)
        #expect(try BackupStore.sha256Hex(ofFile: systemXML) == originalHash)
    }

    @Test("Apple Intelligence status and grounded Was context stay on-device")
    func appleIntelligenceAvailabilityAndGroundedContext() async throws {
        #expect(WasOnDeviceModel.isAvailable == WasOnDeviceModel.status.isAvailable)
        #expect(WasAppleIntelligenceStatus.available.chipLabel == "Apple Intelligence Ready")
        #expect(WasAppleIntelligenceStatus.notEnabled.chipLabel == "Apple Intelligence Off")
        #expect(WasAppleIntelligenceStatus.modelNotReady.chipLabel == "Apple Intelligence Not Ready")
        #expect(!WasAppleIntelligenceStatus.modelNotReady.isAvailable)

        let emptyNotice = WasTriageConversationCopy.generationFailureNotice(for: WasTriageError.emptyResponse)
        #expect(emptyNotice.contains("could not generate a description"))
        #expect(emptyNotice.contains("Ask again to retry"))
        #expect(!emptyNotice.contains("RDR2"))
        #expect(WasTriageMessage(role: .notice, text: emptyNotice).backend == nil)

        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profiles = WorkbenchCatalog.profiles(for: snapshot)
        let rdr2 = profiles.first(where: { $0.id == "rdr2" })
        let context = WasTriageEngine.buildGroundedContext(snapshot: snapshot, activeProfile: rdr2)
        #expect(context.contains("Silicon:"))
        #expect(context.contains("OS28 Fleet:"))
        if rdr2 != nil {
            #expect(context.contains("Active Profile:"))
        }

        if !WasOnDeviceModel.isAvailable {
            await #expect(throws: WasTriageError.unavailable) {
                try await WasTriageEngine().diagnose(
                    question: "What HDR peak nits should I set?",
                    snapshot: snapshot,
                    activeProfile: rdr2
                )
            }
        }
    }

    @Test("WasTriageEngine, Pairing snippets, and HossDiagnosticPacket produce grounded output")
    func wasTriagePairingAndHossPacket() throws {
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profiles = WorkbenchCatalog.profiles(for: snapshot)
        let rdr2 = profiles.first(where: { $0.id == "rdr2" })

        // Verify all 5 chat clients produce snippets targeting `--mcp`
        for client in ChatClient.allCases {
            let snippet = client.snippet(command: "/Applications/Fallacy.app/Contents/MacOS/Fallacy")
            #expect(snippet.contains("--mcp"))
            #expect(snippet.contains("Fallacy"))
        }

        let packet = HossDiagnosticPacket(
            hardware: snapshot,
            auditedBundles: [],
            discoveredGames: [],
            activeProfile: rdr2
        )
        let json = try packet.toPrettyJSON()
        #expect(json.contains("later CLI") || json.contains("fallacy-cli"))
        #expect(json.contains("libgnutls.30.dylib"))
        #expect(json.contains("\"schemaVersion\" : 1"))
    }
}
