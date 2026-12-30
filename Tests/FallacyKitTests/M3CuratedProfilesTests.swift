import Foundation
import Testing
@testable import FallacyKit

@Suite("M3 Curated V1 Profiles, Engine Guardrails, Preset Forking & Recipe JSON")
struct M3CuratedProfilesTests {

    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fallacy-m3-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("WorkbenchCatalog ships all 5 launch games and every default profile passes ProfileValidator")
    func allFiveLaunchGamesValidateCleanly() {
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profiles = WorkbenchCatalog.profiles(for: snapshot)
        #expect(profiles.count == 5)
        let ids = Set(profiles.map(\.id))
        #expect(ids == Set(["rdr2", "kcd1", "bg3-mac", "cyberpunk-mac", "nms-mac"]))

        for profile in profiles {
            let report = ProfileValidator.validate(profile, unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB)
            #expect(report.isValid, "Expected \(profile.id) to validate cleanly: \(report.errors)")
            #expect(!profile.presets.isEmpty)
            #expect(!profile.knobs.isEmpty)
        }
    }

    @Test("ProfileValidator explicitly rejects Dec 26 failure modes (AF=16, DLSS 0/3 black viewport, SSDO High, missing KCD init pool)")
    func dec26RegressionGuardsRejectInvalidStates() {
        // 1. RDR2 anisotropicFiltering = 16 (must be 0..4)
        let afIssues = ProfileValidator.validateRDR2Updates(["anisotropicFiltering": "16"])
        #expect(afIssues.contains(where: { $0.code == "RDR2_AF_ENUM" && $0.severity == .error }))

        // 2. RDR2 dlssIndex=0 + dlssQuality=3 (black 3D viewport bug)
        let dlssIssues = ProfileValidator.validateRDR2Updates(["dlssIndex": "0", "dlssQuality": "3"])
        #expect(dlssIssues.contains(where: { $0.code == "RDR2_DLSS_BLACK_VIEWPORT" && $0.severity == .error }))

        // Valid pair dlssIndex=0 + dlssQuality=5 passes
        let dlssGood = ProfileValidator.validateRDR2Updates(["dlssIndex": "0", "dlssQuality": "5"])
        #expect(dlssGood.isEmpty)

        // 3. RDR2 ssdoResolution=kSettingLevel_High blocked
        let ssdoIssues = ProfileValidator.validateRDR2Updates(["ssdoResolution": "kSettingLevel_High"])
        #expect(ssdoIssues.contains(where: { $0.code == "RDR2_SSDO_HIGH_GUARD" && $0.severity == .error }))

        // 4. KCD missing init-time r_TexturesStreamPoolSize blocked
        let kcdMissing = ProfileValidator.validateKCDUpdates(["r_TexMaxAnisotropy": "16"])
        #expect(kcdMissing.contains(where: { $0.code == "KCD_MISSING_INIT_STREAM_POOL" && $0.severity == .error }))
    }

    @Test("Preset forking, single-knob reset, and JSON recipe export/import round-trip cleanly")
    func presetForkResetAndRecipeRoundTrip() throws {
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        var rdr2 = try #require(WorkbenchCatalog.profiles(for: snapshot).first(where: { $0.id == "rdr2" }))

        // Modify one knob and fork as custom preset
        let idx = try #require(rdr2.knobs.firstIndex(where: { $0.id == "rdr2.reflections" }))
        rdr2.knobs[idx].currentValue = "kSettingLevel_Medium"
        let forked = rdr2.forkCurrentAsPreset(named: "Ultrawide Night")
        #expect(forked.isCustomFork)
        #expect(forked.overrides["rdr2.reflections"] == "kSettingLevel_Medium")

        // Export recipe JSON
        let json = try ProfileValidator.exportRecipeJSON(for: rdr2, presetName: forked.name)
        #expect(json.contains("\"profileID\" : \"rdr2\""))

        // Single-knob reset restores baseline on that knob only
        let didReset = rdr2.resetKnob(id: "rdr2.reflections")
        #expect(didReset)
        #expect(rdr2.knobs[idx].currentValue == rdr2.knobs[idx].baselineValue)

        // Import JSON restores the forked override
        let (reimported, recipe) = try ProfileValidator.importRecipeJSON(json, into: rdr2)
        #expect(recipe.presetName == "Ultrawide Night")
        #expect(reimported.knobs[idx].currentValue == "kSettingLevel_Medium")

        // Importing a corrupted recipe with literal AF=16 must throw validationFailed
        let badJSON = json.replacingOccurrences(of: "\"rdr2.af\" : \"4\"", with: "\"rdr2.af\" : \"16\"")
        #expect(throws: ProfileRecipeError.self) {
            _ = try ProfileValidator.importRecipeJSON(badJSON, into: rdr2)
        }
    }

    @Test("End-to-end ProfileApplier patches and SHA-256 rolls back temp fixtures for all 5 launch games")
    func endToEndApplyAndRollbackAllFiveGames() throws {
        let tmp = try makeTempDir("e2e")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = BackupStore(rootURL: tmp.appending(path: "Backups"))
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profiles = WorkbenchCatalog.profiles(for: snapshot)

        let fixtures: [(id: String, content: String, expectedSubstring: String)] = [
            (
                "rdr2",
                """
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
                  </graphics>
                </rage__fwuiSystemSettingsCollection>
                """,
                #"<dlssQuality value="5" />"#
            ),
            (
                "kcd1",
                "r_MotionBlur = 2\n",
                "r_TexturesStreamPoolSize = "
            ),
            (
                "bg3-mac",
                """
                <?xml version="1.0" encoding="utf-8"?>
                <save><region id="Config"><node id="root"><children>
                  <node id="ConfigEntry"><attribute id="HDRMaxLuminance" type="float" value="400" /></node>
                  <node id="ConfigEntry"><attribute id="FogQuality" type="int32" value="2" /></node>
                </children></node></region></save>
                """,
                #"id="FogQuality" type="int32" value="1""#
            ),
            (
                "cyberpunk-mac",
                """
                {"data":[{"group_name":"/graphics/basic","options":[
                  {"name":"CrowdDensity","value":"High"},
                  {"name":"MetalFXPreset","value":"Balanced"},
                  {"name":"MaxLuminance","value":400}
                ]}]}
                """,
                "\"Quality\""
            ),
            (
                "nms-mac",
                """
                <?xml version="1.0" encoding="utf-8"?>
                <Data template="TkGraphicsSettings">
                  <Property name="AmbientOcclusion" value="GTAO_Ultra" />
                  <Property name="VolumetricsQuality" value="Ultra" />
                  <Property name="FoVOnFoot" value="75.000000" />
                </Data>
                """,
                #"name="AmbientOcclusion" value="GTAO_High""#
            ),
        ]

        for fixture in fixtures {
            let profile = try #require(profiles.first(where: { $0.id == fixture.id }))
            let fileURL = tmp.appending(path: "\(fixture.id)-\(profile.configFileName)")
            try fixture.content.write(to: fileURL, atomically: true, encoding: .utf8)
            let hashBefore = try BackupStore.sha256Hex(ofFile: fileURL)

            let applied = try ProfileApplier.apply(profile: profile, to: fileURL, backupStore: store)
            #expect(applied.patchedText.contains(fixture.expectedSubstring))
            #expect(!applied.diffLines.isEmpty)

            let receipt = try store.rollback(snapshotID: applied.snapshot.id)
            #expect(receipt.verifiedSHA256Matches == 1)
            #expect(try BackupStore.sha256Hex(ofFile: fileURL) == hashBefore)
        }
    }
}
