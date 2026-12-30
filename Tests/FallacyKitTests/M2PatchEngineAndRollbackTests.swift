import Foundation
import Testing
@testable import FallacyKit

@Suite("M2 Patch Engine, LibraryScanner, Universal Packs & SHA-256 Rollback")
struct M2PatchEngineAndRollbackTests {

    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fallacy-m2-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("XML/LSX/MXML patchers validate syntax and round-trip with byte-identical SHA-256 rollback")
    func xmlLsxMxmlRoundTripAndRollback() throws {
        let tmp = try makeTempDir("xml")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = BackupStore(rootURL: tmp.appending(path: "Backups"))

        // 1. RDR2 system.xml
        let rdr2URL = tmp.appending(path: "system.xml")
        let rdr2Original = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rage__fwuiSystemSettingsCollection>
          <graphics>
            <anisotropicFiltering value="2" />
            <msaa value="3" />
            <hdrPeakBrightness value="300" />
          </graphics>
        </rage__fwuiSystemSettingsCollection>
        """
        try rdr2Original.write(to: rdr2URL, atomically: true, encoding: .utf8)
        let rdr2HashBefore = try BackupStore.sha256Hex(ofFile: rdr2URL)

        // 2. BG3 graphicSettings.lsx
        let lsxURL = tmp.appending(path: "graphicSettings.lsx")
        let lsxOriginal = """
        <?xml version="1.0" encoding="utf-8"?>
        <save><region id="Config"><node id="root"><children>
          <node id="ConfigEntry"><attribute id="HDRMaxLuminance" type="float" value="400" /></node>
          <node id="ConfigEntry"><attribute id="FogQuality" type="int32" value="2" /></node>
        </children></node></region></save>
        """
        try lsxOriginal.write(to: lsxURL, atomically: true, encoding: .utf8)
        let lsxHashBefore = try BackupStore.sha256Hex(ofFile: lsxURL)

        // 3. No Man's Sky TKGRAPHICSSETTINGS.MXML
        let mxmlURL = tmp.appending(path: "TKGRAPHICSSETTINGS.MXML")
        let mxmlOriginal = """
        <?xml version="1.0" encoding="utf-8"?>
        <Data template="TkGraphicsSettings">
          <Property name="AmbientOcclusion" value="GTAO_Ultra" />
          <Property name="VolumetricsQuality" value="Ultra" />
        </Data>
        """
        try mxmlOriginal.write(to: mxmlURL, atomically: true, encoding: .utf8)
        let mxmlHashBefore = try BackupStore.sha256Hex(ofFile: mxmlURL)

        let snap = try store.createSnapshot(
            gameID: "xml-suite",
            gameTitle: "XML Suite",
            files: [rdr2URL, lsxURL, mxmlURL],
            reason: "Round-trip test"
        )

        let rdr2Patched = try XMLPatcher.patch(
            xml: rdr2Original,
            updates: ["anisotropicFiltering": "4", "msaa": "0", "hdrPeakBrightness": "600"],
            style: .tagValueAttribute
        )
        #expect(rdr2Patched.contains(#"<anisotropicFiltering value="4" />"#))
        #expect(rdr2Patched.contains(#"<msaa value="0" />"#))
        #expect(rdr2Patched.contains(#"<hdrPeakBrightness value="600" />"#))
        try rdr2Patched.write(to: rdr2URL, atomically: true, encoding: .utf8)

        let lsxPatched = try XMLPatcher.patch(
            xml: lsxOriginal,
            updates: ["HDRMaxLuminance": "600", "FogQuality": "1"],
            style: .lsxAttribute
        )
        #expect(lsxPatched.contains(#"id="HDRMaxLuminance" type="float" value="600""#))
        try lsxPatched.write(to: lsxURL, atomically: true, encoding: .utf8)

        let mxmlPatched = try XMLPatcher.patch(
            xml: mxmlOriginal,
            updates: ["VolumetricsQuality": "High"],
            style: .mxmlProperty
        )
        #expect(mxmlPatched.contains(#"name="VolumetricsQuality" value="High""#))
        try mxmlPatched.write(to: mxmlURL, atomically: true, encoding: .utf8)

        // Rollback and verify exact SHA-256 byte-identity
        let receipt = try store.rollback(snapshotID: snap.id)
        #expect(receipt.restoredFileCount == 3)
        #expect(receipt.verifiedSHA256Matches == 3)
        #expect(try BackupStore.sha256Hex(ofFile: rdr2URL) == rdr2HashBefore)
        #expect(try BackupStore.sha256Hex(ofFile: lsxURL) == lsxHashBefore)
        #expect(try BackupStore.sha256Hex(ofFile: mxmlURL) == mxmlHashBefore)
    }

    @Test("CryEngine CFG, JSON (Cyberpunk 2077), INI (cxbottle.conf), and Wine system.reg round-trip + rollback")
    func cfgJsonIniRegRoundTrip() throws {
        let tmp = try makeTempDir("formats")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = BackupStore(rootURL: tmp.appending(path: "Backups"))

        // 1. CryEngine newly created user.cfg
        let userCfgURL = tmp.appending(path: "user.cfg")

        // 2. Cyberpunk 2077 UserSettings.json
        let cpURL = tmp.appending(path: "UserSettings.json")
        let cpOriginal = """
        {
          "data": [
            {
              "group_name": "/graphics/basic",
              "options": [
                {"name": "CrowdDensity", "value": "High"},
                {"name": "MaxLuminance", "value": 400}
              ]
            }
          ]
        }
        """
        try cpOriginal.write(to: cpURL, atomically: true, encoding: .utf8)
        let cpHash = try BackupStore.sha256Hex(ofFile: cpURL)

        // 3. CrossOver cxbottle.conf
        let cxURL = tmp.appending(path: "cxbottle.conf")
        let cxOriginal = """
        [Bottle]
        "WineArch" = "arm64"

        [EnvironmentVariables]
        "MTL_HUD_ENABLED" = "1"
        """
        try cxOriginal.write(to: cxURL, atomically: true, encoding: .utf8)
        let cxHash = try BackupStore.sha256Hex(ofFile: cxURL)

        // 4. Wine system.reg
        let regURL = tmp.appending(path: "system.reg")
        let regOriginal = """
        WINE REGISTRY Version 2

        [System\\\\CurrentControlSet\\\\Services\\\\winebus] 1735249852
        "DisableHidraw"=dword:00000000
        """
        try regOriginal.write(to: regURL, atomically: true, encoding: .utf8)
        let regHash = try BackupStore.sha256Hex(ofFile: regURL)

        let snap = try store.createSnapshot(
            gameID: "multi-fmt",
            gameTitle: "Multi Format",
            files: [userCfgURL, cpURL, cxURL, regURL],
            reason: "All 4 formats test"
        )

        // Apply patches
        let cfgOut = try CryEngineCFGPatcher.patch(
            cfg: "",
            updates: ["r_TexturesStreamPoolSize": "6144", "r_ssdoHalfRes": "0"]
        )
        #expect(cfgOut.contains("r_TexturesStreamPoolSize = 6144"))
        try cfgOut.write(to: userCfgURL, atomically: true, encoding: .utf8)

        let cpOut = try JSONPatcher.patch(json: cpOriginal, updates: ["MaxLuminance": "600", "CrowdDensity": "Medium"])
        #expect(cpOut.contains("\"value\" : 600") || cpOut.contains("\"value\":600"))
        #expect(cpOut.contains("\"Medium\""))
        try cpOut.write(to: cpURL, atomically: true, encoding: .utf8)

        let (_, cxPreview) = try UniversalPacks.applyCrossOverHygienePack(
            cxbottleConfURL: cxURL,
            gameID: "cx",
            gameTitle: "CX",
            backupStore: BackupStore(rootURL: tmp.appending(path: "SubBackups"))
        )
        #expect(cxPreview.afterText.contains("\"WINEMSYNC\" = \"1\""))
        #expect(cxPreview.afterText.contains("\"MTL_HUD_ENABLED\" = \"0\""))

        let (_, regPreview) = try UniversalPacks.applyDualSenseWinebusPack(
            systemRegURL: regURL,
            gameID: "reg",
            gameTitle: "REG",
            backupStore: BackupStore(rootURL: tmp.appending(path: "SubBackups"))
        )
        #expect(regPreview.afterText.contains("\"DisableHidraw\"=dword:00000001"))
        #expect(regPreview.afterText.contains("\"Enable SDL\"=dword:00000001"))
        #expect(regPreview.afterText.contains("\"Map Controllers\"=dword:00000001"))

        let controlSetURL = tmp.appending(path: "controlset-system.reg")
        let controlSetOriginal = """
        WINE REGISTRY Version 2

        [System\\\\ControlSet001\\\\Services\\\\winebus] 1735249852
        "DisableHidraw"=dword:00000000
        """
        try controlSetOriginal.write(to: controlSetURL, atomically: true, encoding: .utf8)
        let controlPreview = try UniversalPacks.previewDualSenseWinebusPack(systemRegURL: controlSetURL)
        #expect(controlPreview.afterText.contains("[System\\\\ControlSet001\\\\Services\\\\winebus]"))
        #expect(!controlPreview.afterText.contains("[System\\\\CurrentControlSet\\\\Services\\\\winebus]"))
        #expect(controlPreview.afterText.contains("\"Enable SDL\"=dword:00000001"))
        #expect(controlPreview.afterText.contains("\"Map Controllers\"=dword:00000001"))
        #expect(controlPreview.afterText.contains("\"DisableHidraw\"=dword:00000001"))

        let bothSetsURL = tmp.appending(path: "bothsets-system.reg")
        let bothSetsOriginal = """
        WINE REGISTRY Version 2

        [System\\\\CurrentControlSet\\\\Services\\\\winebus] 1735249852
        "DisableHidraw"=dword:00000001
        "Enable SDL"=dword:00000001
        "Map Controllers"=dword:00000001

        [System\\\\ControlSet001\\\\Services\\\\winebus] 1735249852
        "DisableHidraw"=dword:00000000
        """
        try bothSetsOriginal.write(to: bothSetsURL, atomically: true, encoding: .utf8)
        let bothPreview = try UniversalPacks.previewDualSenseWinebusPack(systemRegURL: bothSetsURL)
        #expect(!bothPreview.isAlreadyCompliant)
        let controlSlice = bothPreview.afterText.components(separatedBy: "[System\\\\ControlSet001\\\\Services\\\\winebus]").last ?? ""
        #expect(controlSlice.contains("\"Enable SDL\"=dword:00000001"))
        #expect(controlSlice.contains("\"Map Controllers\"=dword:00000001"))
        #expect(controlSlice.contains("\"DisableHidraw\"=dword:00000001"))

        // Rollback removes newly created user.cfg and restores cpURL/cxURL/regURL byte-for-byte!
        let receipt = try store.rollback(snapshotID: snap.id)
        #expect(receipt.removedNewFileCount == 1)
        #expect(receipt.restoredFileCount == 3)
        #expect(receipt.verifiedSHA256Matches == 3)
        #expect(!FileManager.default.fileExists(atPath: userCfgURL.path))
        #expect(try BackupStore.sha256Hex(ofFile: cpURL) == cpHash)
        #expect(try BackupStore.sha256Hex(ofFile: cxURL) == cxHash)
        #expect(try BackupStore.sha256Hex(ofFile: regURL) == regHash)
    }

    @Test("CrossOverHygienePack skips WINEMSYNC=1 on Hadron inproc_sync runtimes")
    func hadronInprocSyncSkipsWinemsync() throws {
        let tmp = try makeTempDir("hadron")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let conf = tmp.appending(path: "cxbottle.conf")
        try "[Bottle]\n".write(to: conf, atomically: true, encoding: .utf8)

        let preview = try UniversalPacks.previewCrossOverHygienePack(
            cxbottleConfURL: conf,
            isHadronInprocSync: true
        )
        #expect(preview.isAlreadyCompliant)
        #expect(preview.diffLines.isEmpty)
        #expect(preview.skippedReason?.contains("inproc_sync") == true)
    }

    @Test("LibraryScanner detects CrossOver bottles, native Mac configs, and marks MAS containers read-only")
    func libraryScannerDiscoveryAndMASBoundary() throws {
        let tmp = try makeTempDir("scan")
        defer { try? FileManager.default.removeItem(at: tmp) }

        // CrossOver bottle with RDR2 system.xml
        let bottle = tmp.appending(path: "RDR2Bottle")
        let rdr2Settings = bottle.appending(path: "drive_c/users/demo/Documents/Rockstar Games/Red Dead Redemption 2/Settings")
        try FileManager.default.createDirectory(at: rdr2Settings, withIntermediateDirectories: true)
        try "\"WineArch\" = \"arm64\"\n".write(to: bottle.appending(path: "cxbottle.conf"), atomically: true, encoding: .utf8)
        try "WINE REGISTRY Version 2\n".write(to: bottle.appending(path: "system.reg"), atomically: true, encoding: .utf8)
        try "<rage__fwuiSystemSettingsCollection/>".write(to: rdr2Settings.appending(path: "system.xml"), atomically: true, encoding: .utf8)

        // Native Mac BG3 config
        let bg3Dir = tmp.appending(path: "Larian Studios/Baldur's Gate 3")
        try FileManager.default.createDirectory(at: bg3Dir, withIntermediateDirectories: true)
        try "<save/>".write(to: bg3Dir.appending(path: "graphicSettings.lsx"), atomically: true, encoding: .utf8)

        let discovered = LibraryScanner.scan(rootURL: tmp)
        #expect(discovered.contains(where: { $0.sourceKind == .crossOverBottle && $0.profileID == "rdr2" && $0.isWritable }))
        #expect(discovered.contains(where: { $0.sourceKind == .nativeMac && $0.profileID == "bg3-mac" && $0.isWritable }))

        // Honest read-only MAS container check
        #expect(LibraryScanner.isMASContainerPath("/Users/demo/Library/Containers/com.capcom.re4/Data/Documents/config.ini"))
        #expect(!LibraryScanner.isMASContainerPath("/Users/demo/Documents/Larian Studios/Baldur's Gate 3/graphicSettings.lsx"))
    }

    @Test("Default library roots and scanner find nested Wine prefixes outside the old shallow trees")
    func nestedPrefixDiscoveryAndDefaultRoots() throws {
        let tmp = try makeTempDir("nested-prefix")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let home = tmp.appending(path: "home")
        let support = home.appending(path: "Library/Application Support")
        let nestedPrefix = support.appending(path: "Far Cry 6/Preserved Test Profile 2026-12-14/prefix")
        try FileManager.default.createDirectory(at: nestedPrefix.appending(path: "drive_c"), withIntermediateDirectories: true)
        try "WINE REGISTRY Version 2\n".write(to: nestedPrefix.appending(path: "system.reg"), atomically: true, encoding: .utf8)

        let metalsharp = home.appending(path: ".metalsharp/prefix-ubisoft")
        try FileManager.default.createDirectory(at: metalsharp.appending(path: "drive_c"), withIntermediateDirectories: true)
        try "WINE REGISTRY Version 2\n".write(to: metalsharp.appending(path: "system.reg"), atomically: true, encoding: .utf8)

        let volumes = tmp.appending(path: "Volumes")
        let volumePrefix = volumes.appending(path: "GameDisk/Library/Application Support/Far Cry 6/501/ARM64-GPTK4/prefix")
        try FileManager.default.createDirectory(at: volumePrefix.appending(path: "drive_c"), withIntermediateDirectories: true)
        try "WINE REGISTRY Version 2\n".write(to: volumePrefix.appending(path: "system.reg"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: volumes.appending(path: "TimeMachine"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: volumes.appending(path: "Macintosh HD"), withIntermediateDirectories: true)

        let roots = LibraryRootStore.defaultLibraryRoots(home: home, volumesRoot: volumes)
        #expect(roots.contains(where: { $0.path.hasSuffix("/Library/Application Support") }))
        #expect(roots.contains(where: { $0.path.hasSuffix("/.metalsharp") }))
        #expect(roots.contains(where: { $0.lastPathComponent == "GameDisk" }))
        #expect(!roots.contains(where: { $0.lastPathComponent == "TimeMachine" }))
        #expect(!roots.contains(where: { $0.lastPathComponent == "Macintosh HD" }))

        let supportGames = LibraryScanner.scan(rootURL: support)
        #expect(supportGames.contains(where: {
            $0.sourceKind == .standalonePrefix
                && ($0.registryPath ?? "").hasSuffix("/Far Cry 6/Preserved Test Profile 2026-12-14/prefix/system.reg")
                && $0.title == "Far Cry 6"
        }))
        #expect(!supportGames.contains(where: { $0.sourceKind == .nativeMac && $0.title == "system.reg" }))

        let metalsharpGames = LibraryScanner.scan(rootURL: home.appending(path: ".metalsharp"))
        #expect(metalsharpGames.contains(where: {
            ($0.registryPath ?? "").hasSuffix("/.metalsharp/prefix-ubisoft/system.reg")
        }))

        let volumeGames = LibraryScanner.scan(rootURL: volumes.appending(path: "GameDisk"))
        #expect(volumeGames.contains(where: {
            $0.sourceKind == .standalonePrefix
                && ($0.registryPath ?? "").hasSuffix("/Far Cry 6/501/ARM64-GPTK4/prefix/system.reg")
                && $0.title == "Far Cry 6"
        }))
        #expect(!volumeGames.contains(where: { $0.sourceKind == .nativeMac && $0.title == "system.reg" }))
    }

    @Test("BackupStore archives stale RDR2 DX12 pipeline caches non-destructively")
    func archiveStaleDX12Caches() throws {
        let tmp = try makeTempDir("dx12")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Data([1, 2, 3]).write(to: tmp.appending(path: "sga_win32_60_final_init.d3d12PipelineCacheWindows"))
        try Data([4, 5, 6]).write(to: tmp.appending(path: "sga_win32_60_final_init.vk"))
        try "<ok/>".write(to: tmp.appending(path: "system.xml"), atomically: true, encoding: .utf8)

        let archived = try BackupStore.archiveStaleDX12Caches(in: tmp)
        #expect(archived.count == 2)
        #expect(FileManager.default.fileExists(atPath: tmp.appending(path: "system.xml").path))
        #expect(!FileManager.default.fileExists(atPath: tmp.appending(path: "sga_win32_60_final_init.vk").path))
    }

    @Test("LibraryScanner skips package contents and configs past the search depth")
    func libraryScannerBoundsConfigSearch() throws {
        let tmp = try makeTempDir("bounded")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let visible = tmp.appending(path: "Larian Studios/Baldur's Gate 3")
        try FileManager.default.createDirectory(at: visible, withIntermediateDirectories: true)
        try "<save/>".write(to: visible.appending(path: "graphicSettings.lsx"), atomically: true, encoding: .utf8)

        let packaged = tmp.appending(path: "SomeGame.app/Contents/Resources")
        try FileManager.default.createDirectory(at: packaged, withIntermediateDirectories: true)
        try "<save/>".write(to: packaged.appending(path: "graphicSettings.lsx"), atomically: true, encoding: .utf8)

        var deep = tmp.appending(path: "deep")
        for index in 0..<(LibraryScanner.maxConfigSearchDepth + 2) {
            deep = deep.appending(path: "d\(index)")
        }
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try "<save/>".write(to: deep.appending(path: "graphicSettings.lsx"), atomically: true, encoding: .utf8)

        let discovered = LibraryScanner.scan(rootURL: tmp)
        #expect(discovered.contains(where: { $0.profileID == "bg3-mac" && $0.configPaths.contains(where: { $0.contains("Larian Studios") }) }))
        #expect(!discovered.contains(where: { $0.configPaths.contains(where: { $0.contains("SomeGame.app") }) }))
        #expect(!discovered.contains(where: { $0.configPaths.contains(where: { $0.contains("/deep/") }) }))
    }

    @Test("BackupStore migrates sandboxed snapshots and can still roll them back")
    func backupStoreMigratesLegacySandboxedVault() throws {
        let tmp = try makeTempDir("legacy-backups")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let sourceFile = tmp.appending(path: "system.xml")
        try "<before/>".write(to: sourceFile, atomically: true, encoding: .utf8)

        let legacyRoot = tmp.appending(path: "Containers/com.lucidit.Fallacy/Data/Library/Application Support/Fallacy/Backups")
        let legacyStore = BackupStore(rootURL: legacyRoot)
        let snap = try legacyStore.createSnapshot(
            gameID: "rdr2",
            gameTitle: "Red Dead Redemption 2",
            files: [sourceFile],
            reason: "legacy sandboxed snapshot"
        )

        try "<after/>".write(to: sourceFile, atomically: true, encoding: .utf8)

        let newRoot = tmp.appending(path: "Application Support/Fallacy/Backups")
        let copied = BackupStore.migrateLegacySandboxedBackups(from: legacyRoot, to: newRoot)
        #expect(copied == 1)

        let migrated = BackupStore(rootURL: newRoot, fallbackRootURLs: [legacyRoot])
        #expect(migrated.listSnapshots().contains(where: { $0.id == snap.id }))
        let receipt = try migrated.rollback(snapshotID: snap.id)
        #expect(receipt.verifiedSHA256Matches == 1)
        #expect(try String(contentsOf: sourceFile, encoding: .utf8) == "<before/>")

        // Fallback still finds a snapshot that was not copied.
        try FileManager.default.removeItem(at: newRoot.appending(path: snap.id))
        let fallbackOnly = BackupStore(rootURL: newRoot, fallbackRootURLs: [legacyRoot])
        #expect(fallbackOnly.listSnapshots().contains(where: { $0.id == snap.id }))
        try "<after/>".write(to: sourceFile, atomically: true, encoding: .utf8)
        _ = try fallbackOnly.rollback(snapshotID: snap.id)
        #expect(try String(contentsOf: sourceFile, encoding: .utf8) == "<before/>")
    }
}
