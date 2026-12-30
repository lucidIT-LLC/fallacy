import Foundation
import Testing
@testable import FallacyKit

@Suite("FallacyKit M0 Verification")
struct FallacyKitTests {

    @Test("HardwareProbe reads live Apple Silicon, GPU, memory, and active display")
    func hardwareProbeLive() {
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        #expect(!snapshot.silicon.chipName.isEmpty)
        #expect(snapshot.silicon.totalCPUCores > 0)
        #expect(snapshot.silicon.unifiedMemoryGB >= 8)
        #expect(snapshot.silicon.architecture == "arm64")
        #expect(snapshot.silicon.metalTier != "Unavailable")
        #expect(!snapshot.displays.isEmpty)
        if let primary = snapshot.primaryDisplay {
            #expect(primary.pixelWidth > 0)
            #expect(primary.pixelHeight > 0)
            #expect(primary.activeRefreshHz >= 24.0)
        }
        #expect(["nominal", "fair", "serious", "critical", "unknown"].contains(snapshot.machineState.thermalState))
        #expect(!snapshot.machineState.powerSource.isEmpty)
        #expect(snapshot.machineState.headroom == .ample || snapshot.machineState.headroom == .balanced || snapshot.machineState.headroom == .constrained)
    }

    @Test("MachOAuditor classifies arm64, x86_64, universal FAT, and non-Mach-O headers")
    func machOHeaderClassification() {
        // MH_MAGIC_64 (LE) + CPU_TYPE_ARM64 (0x0100000C LE)
        let arm64Header = Data([
            0xCF, 0xFA, 0xED, 0xFE,
            0x0C, 0x00, 0x00, 0x01,
        ])
        #expect(MachOAuditor.inspectHeaderData(arm64Header) == .arm64)

        // MH_MAGIC_64 (LE) + CPU_TYPE_X86_64 (0x01000007 LE)
        let x86Header = Data([
            0xCF, 0xFA, 0xED, 0xFE,
            0x07, 0x00, 0x00, 0x01,
        ])
        #expect(MachOAuditor.inspectHeaderData(x86Header) == .x86_64)

        // FAT_MAGIC (BE 0xCAFEBABE), 2 slices: x86_64 + arm64
        var fat = Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x02])
        fat.append(contentsOf: [0x01, 0x00, 0x00, 0x07] + [UInt8](repeating: 0, count: 16))
        fat.append(contentsOf: [0x01, 0x00, 0x00, 0x0C] + [UInt8](repeating: 0, count: 16))
        #expect(MachOAuditor.inspectHeaderData(fat) == .universal)

        // Plain text is not Mach-O
        #expect(MachOAuditor.inspectHeaderData(Data("hello world".utf8)) == .notMachO)
    }

    @Test("MCPServer handles initialize, ping, tools/list, and live hardware_snapshot")
    func mcpServerProtocolAndHardwareSnapshot() async throws {
        let server = MCPServer(version: "0.1.0-test")

        let initReply = try #require(await server.handle(
            line: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#
        ))
        let initObj = try #require(JSONSerialization.jsonObject(with: Data(initReply.utf8)) as? [String: Any])
        let initResult = try #require(initObj["result"] as? [String: Any])
        #expect(initResult["protocolVersion"] as? String == "2025-06-18")
        let serverInfo = try #require(initResult["serverInfo"] as? [String: Any])
        #expect(serverInfo["name"] as? String == "Fallacy")

        let listReply = try #require(await server.handle(
            line: #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
        ))
        let listObj = try #require(JSONSerialization.jsonObject(with: Data(listReply.utf8)) as? [String: Any])
        let listResult = try #require(listObj["result"] as? [String: Any])
        let tools = try #require(listResult["tools"] as? [[String: Any]])
        let toolNames = Set(tools.compactMap { $0["name"] as? String })
        #expect(toolNames == Set([
            "hardware_snapshot",
            "library_scan",
            "rosetta_audit",
            "game_inspect",
            "profile_preview",
            "profile_apply",
            "backup_list",
            "backup_rollback",
            "settings_locate",
            "settings_read",
            "settings_preview",
            "settings_apply",
        ]))

        let callReply = try #require(await server.handle(
            line: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"hardware_snapshot","arguments":{"include_bookmarked_os28":false}}}"#
        ))
        let callObj = try #require(JSONSerialization.jsonObject(with: Data(callReply.utf8)) as? [String: Any])
        let callResult = try #require(callObj["result"] as? [String: Any])
        #expect(callResult["isError"] as? Bool == false)
        let content = try #require(callResult["content"] as? [[String: Any]])
        let payloadText = try #require(content.first?["text"] as? String)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(HardwareSnapshot.self, from: Data(payloadText.utf8))
        #expect(!decoded.silicon.chipName.isEmpty)
        #expect(decoded.silicon.totalCPUCores > 0)

        let unknownReply = try #require(await server.handle(
            line: #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"does_not_exist","arguments":{}}}"#
        ))
        let unknownObj = try #require(JSONSerialization.jsonObject(with: Data(unknownReply.utf8)) as? [String: Any])
        #expect(unknownObj["error"] != nil)

        // Notifications return nil.
        let notifReply = await server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        #expect(notifReply == nil)
    }

    @Test("WorkbenchCatalog calibrates HDR peak nits from live EDID and enforces RDR2 enum bounds")
    func workbenchCatalogCalibration() throws {
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profiles = WorkbenchCatalog.profiles(for: snapshot)
        let rdr2 = try #require(profiles.first(where: { $0.id == "rdr2" }))

        let afKnob = try #require(rdr2.knobs.first(where: { $0.id == "rdr2.af" }))
        #expect(afKnob.options == ["0", "1", "2", "3", "4"])
        #expect(afKnob.currentValue == "4")

        if let expectedPeak = snapshot.primaryDisplay?.recommendedGameHDRPeakNits {
            let hdrKnob = try #require(rdr2.knobs.first(where: { $0.id == "rdr2.hdrPeak" }))
            #expect(hdrKnob.currentValue == "\(expectedPeak)")
        }
        #expect(!rdr2.pendingDiffLines.isEmpty)
    }

    @Test("LibraryRootStore persists extra folders and covers nested paths")
    func libraryRootStoreRoundTrip() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appending(path: "fallacy-lib-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = LibraryRootStore(fileURL: tmpDir.appending(path: "library-roots.json"), includeDefaultRoots: false)
        let gamesFolder = tmpDir.appending(path: "Games")
        let nestedGame = gamesFolder.appending(path: "RDR2/system.xml")
        try FileManager.default.createDirectory(at: gamesFolder, withIntermediateDirectories: true)

        try store.add(gamesFolder)
        #expect(store.covers(nestedGame))
        #expect(store.coveringPath(for: nestedGame) == LibraryRootStore.key(gamesFolder))

        try store.remove(gamesFolder)
        #expect(!store.covers(nestedGame))
    }
}
