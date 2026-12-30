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
        #expect(ChatTuningEngine.sanitizeProposedValue(", 60", current: "60") == "60")
        #expect(ChatTuningEngine.sanitizeProposedValue(": 60", current: "60") == "60")
        #expect(ChatTuningEngine.sanitizeProposedValue("true", current: "on") == "on")
        #expect(ChatTuningEngine.sanitizeProposedValue("`60`", current: "60") == "60")
        #expect(ChatTuningEngine.sanitizeProposedValue("`on`", current: "on") == "on")
        #expect(ChatTuningEngine.sanitizeProposedValue(");", current: "2") == "")
    }

    @Test("Goal requests reject changes that contradict the setting scale")
    func goalDirectionRejectsWrongWayChanges() throws {
        let tmp = try makeTempDir("direction")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try """
        //LOD's to drop on models, lower numbers are higher quality
        MeshQuality = "0" // 0 to 2

        //Number of mips to drop on streamed textures, lower numbers are higher quality
        TextureQuality = "0" // 0 to 3

        //Frame rate cap (0 for none)
        MaxFPS = "73" // 0 to 1000
        """.write(to: config, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: config)

        let lookBetter = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise texture quality.",
                changes: [
                    ChatTuningModelChange(key: "TextureQuality", value: "1", reason: "looks"),
                    ChatTuningModelChange(key: "MeshQuality", value: "1", reason: "looks"),
                ]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make it look better"
        )
        #expect(lookBetter.changes.isEmpty)
        #expect(lookBetter.rejected.contains(where: { $0.code == "GOAL_DIRECTION" }))
        #expect(lookBetter.summary.contains("Nothing useful can change"))

        let ssao = tmp.appending(path: "ssao.ini")
        try """
        SSAOTechnique = "GTAO Ultra Quality" //  Disabled, HEMIAO, GTAO Low Quality, GTAO Medium Quality, GTAO High Quality, or GTAO Ultra Quality
        """.write(to: ssao, atomically: true, encoding: .utf8)
        let ssaoDocument = try GameSettingsCodec.load(from: ssao)
        let ssaoLook = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Lower SSAO.",
                changes: [ChatTuningModelChange(key: "SSAOTechnique", value: "GTAO High Quality", reason: "looks")]
            ),
            document: ssaoDocument,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make it look better"
        )
        #expect(!ssaoLook.changes.contains(where: { $0.key == "SSAOTechnique" && $0.toValue.contains("High") }))

        let smoother = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Cap the frame rate.",
                changes: [ChatTuningModelChange(key: "MaxFPS", value: "60", reason: "cap")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(smoother.changes.map(\.key) == ["MaxFPS"])

        let shadowsOff = tmp.appending(path: "shadows.ini")
        try """
        DisableDynamicLightShadows = "0" // 0 or 1
        """.write(to: shadowsOff, atomically: true, encoding: .utf8)
        let shadowDocument = try GameSettingsCodec.load(from: shadowsOff)
        let shadowProposal = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Turn dynamic shadows off.",
                changes: [ChatTuningModelChange(key: "DisableDynamicLightShadows", value: "1", reason: "faster")]
            ),
            document: shadowDocument,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(shadowProposal.changes.map(\.toValue) == ["1"])

        let followUp = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise textures again.",
                changes: [ChatTuningModelChange(key: "TextureQuality", value: "1", reason: "again")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "a bit less",
            conversation: [ChatTuningTurn(request: "make it look better", summary: "Raised textures.", changes: ["TextureQuality 0->1"])]
        )
        #expect(followUp.changes.isEmpty)
        #expect(followUp.rejected.contains(where: { $0.code == "FOLLOW_UP_DIRECTION" || $0.code == "GOAL_DIRECTION" }))

        let noPrevious = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise textures.",
                changes: [ChatTuningModelChange(key: "TextureQuality", value: "1", reason: "again")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "a bit less",
            conversation: [ChatTuningTurn(request: "make it look better", summary: "Nothing useful can change.", changes: [])]
        )
        #expect(noPrevious.changes.isEmpty)
        #expect(noPrevious.summary.contains("no previous change"))
    }

    @Test("Smoother requests reject heavier Half-Life quality settings")
    func smootherRejectsHeavierHalfLifeSettings() throws {
        let tmp = try makeTempDir("hl2dir")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "videoconfig_mac.cfg")
        try """
        "videoconfig"
        {
          "ScreenMSAA" "2"
          "ShadowDepthTexture" "1"
          "mat_hdr_level" "2"
          "mat_forceaniso" "4"
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        let proposal = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise quality.",
                changes: [
                    ChatTuningModelChange(key: "ScreenMSAA", value: "3", reason: "aa"),
                    ChatTuningModelChange(key: "ShadowDepthTexture", value: "2", reason: "shadow"),
                    ChatTuningModelChange(key: "mat_hdr_level", value: "3", reason: "hdr"),
                    ChatTuningModelChange(key: "mat_forceaniso", value: "3", reason: "aniso"),
                ]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(!proposal.changes.contains(where: { ["ScreenMSAA", "ShadowDepthTexture", "mat_hdr_level"].contains($0.key) && Int($0.toValue) ?? 0 > Int($0.fromValue) ?? 0 }))
        #expect(proposal.changes.contains(where: { $0.key == "mat_forceaniso" && $0.toValue == "3" }))
    }

    @Test("A wrong-direction smoother proposal still offers a cheaper Half-Life change")
    func smootherRecoversWhenModelRaisesHalfLifeQuality() throws {
        let tmp = try makeTempDir("hl2recover")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "videoconfig_mac.cfg")
        try """
        "videoconfig"
        {
          "ScreenMSAA" "2"
          "ShadowDepthTexture" "1"
          "mat_hdr_level" "2"
          "r_waterforceexpensive" "1"
          "r_waterforcereflectentities" "1"
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        let proposal = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise anti-aliasing.",
                changes: [ChatTuningModelChange(key: "ScreenMSAA", value: "3", reason: "aa")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(!proposal.changes.isEmpty)
        #expect(proposal.changes.allSatisfy { change in
            guard let from = Int(change.fromValue), let to = Int(change.toValue) else { return false }
            return to < from
        })
        #expect(!proposal.changes.contains(where: { $0.key == "ScreenMSAA" && $0.toValue == "3" }))
        #expect(!proposal.summary.contains("Nothing useful can change"))
        #expect(proposal.summary.contains("wrong way") || proposal.summary.contains("matches the request"))
    }

    @Test("A bit less eases an accepted Black Ops III smoother change")
    func followUpLessEasesAcceptedSmootherChange() throws {
        let tmp = try makeTempDir("bo3less")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try """
        //Number of mips to drop on streamed textures, lower numbers are higher quality
        TextureQuality = "0" // 0 to 3

        //LOD's to drop on models, lower numbers are higher quality
        MeshQuality = "0" // 0 to 2
        """.write(to: config, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: config)
        let smoother = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Drop texture mips.",
                changes: [
                    ChatTuningModelChange(key: "TextureQuality", value: "2", reason: "faster"),
                    ChatTuningModelChange(key: "MeshQuality", value: "2", reason: "faster"),
                ]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(smoother.changes.contains(where: { $0.key == "TextureQuality" && $0.toValue == "2" }))

        let oneStep = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Drop one mip.",
                changes: [ChatTuningModelChange(key: "TextureQuality", value: "1", reason: "faster")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(oneStep.changes.contains(where: { $0.key == "TextureQuality" && $0.toValue == "2" }))

        let lookBetter = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise textures.",
                changes: [ChatTuningModelChange(key: "TextureQuality", value: "1", reason: "looks")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make it look better"
        )
        #expect(!lookBetter.changes.contains(where: { $0.key == "TextureQuality" && (Int($0.toValue) ?? 0) > 0 }))

        let followUp = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise textures again.",
                changes: [ChatTuningModelChange(key: "TextureQuality", value: "2", reason: "again")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "a bit less",
            conversation: [ChatTuningTurn(
                request: "make this run smoother",
                summary: smoother.summary,
                changes: smoother.changes.map { "\($0.key) \($0.fromValue)->\($0.toValue)" }
            )]
        )
        #expect(followUp.changes.contains(where: { $0.key == "TextureQuality" && $0.toValue == "1" }))
        #expect(!followUp.changes.contains(where: { $0.key == "TextureQuality" && $0.toValue == "2" }))
        #expect(!followUp.summary.contains("no previous change"))
        #expect(!followUp.summary.contains("Nothing useful can change"))
    }

    @Test("Ample Macs open look-better further, and constrained Macs back smoother off further")
    func proposalsFollowMachineHeadroom() throws {
        let tmp = try makeTempDir("headroom")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "config.ini")
        try """
        ScreenMSAA = "0" // 0 to 8
        mat_hdr_level = "1" // 0 to 3
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)

        let ample = DemoFixtures.hardwareSnapshot()
        let constrainedState = MachineStateTelemetry(
            thermalState: "serious",
            isLowPowerModeEnabled: true,
            powerSource: "Battery Power",
            headroom: .constrained
        )
        let constrained = HardwareSnapshot(
            silicon: ample.silicon,
            displays: ample.displays,
            controllers: ample.controllers,
            os28Summary: ample.os28Summary,
            machineState: constrainedState
        )

        let lookAmple = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise MSAA.",
                changes: [ChatTuningModelChange(key: "ScreenMSAA", value: "1", reason: "looks")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make it look better",
            snapshot: ample
        )
        #expect(lookAmple.changes.contains(where: { $0.key == "ScreenMSAA" && $0.toValue == "2" }))

        let lookConstrained = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise MSAA.",
                changes: [ChatTuningModelChange(key: "ScreenMSAA", value: "1", reason: "looks")]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 16,
            request: "make it look better",
            snapshot: constrained
        )
        #expect(lookConstrained.changes.contains(where: { $0.key == "ScreenMSAA" && $0.toValue == "1" }))

        let smoothURL = tmp.appending(path: "smooth.ini")
        try """
        ScreenMSAA = "4" // 0 to 8
        """.write(to: smoothURL, atomically: true, encoding: .utf8)
        let smoothDocument = try GameSettingsCodec.load(from: smoothURL)
        let smoothConstrained = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Lower MSAA.",
                changes: [ChatTuningModelChange(key: "ScreenMSAA", value: "3", reason: "faster")]
            ),
            document: smoothDocument,
            profile: nil,
            unifiedMemoryGB: 16,
            request: "make this run smoother",
            snapshot: constrained
        )
        #expect(smoothConstrained.changes.contains(where: { $0.key == "ScreenMSAA" && $0.toValue == "2" }))
    }

    @Test("Already-current goal values are reported as no useful change")
    func alreadyCurrentGoalSaysSo() throws {
        let tmp = try makeTempDir("current")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "gamerprofile.xml")
        try """
        <?xml version="1.0"?>
        <GamerProfile>
          <RenderProfile VSyncPreset="on" DynamicResolutionFrameRateLimit="60" Quality="ultrahigh" />
        </GamerProfile>
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        let proposal = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Cap the frame rate and turn vsync on.",
                changes: [
                    ChatTuningModelChange(key: "RenderProfile.DynamicResolutionFrameRateLimit", value: "60", reason: "cap"),
                    ChatTuningModelChange(key: "RenderProfile.VSyncPreset", value: "true", reason: "sync"),
                ]
            ),
            document: document,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(!proposal.changes.contains(where: { $0.key.contains("DynamicResolutionFrameRateLimit") || $0.key.contains("VSyncPreset") }))
        #expect(proposal.changes.allSatisfy { $0.fromValue != $0.toValue })
        if proposal.changes.isEmpty {
            #expect(proposal.summary.contains("already at that end"))
        }
        #expect(!proposal.summary.contains("Cap the frame rate"))

        let alreadyCheap = tmp.appending(path: "already-cheap.xml")
        try """
        <?xml version="1.0"?>
        <GamerProfile>
          <RenderProfile VSyncPreset="on" DynamicResolutionFrameRateLimit="60" Quality="low" MotionBlur="0" />
        </GamerProfile>
        """.write(to: alreadyCheap, atomically: true, encoding: .utf8)
        let cheapDocument = try GameSettingsCodec.load(from: alreadyCheap)
        let cheapProposal = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Cap the frame rate and turn vsync on.",
                changes: [
                    ChatTuningModelChange(key: "RenderProfile.DynamicResolutionFrameRateLimit", value: "60", reason: "cap"),
                    ChatTuningModelChange(key: "RenderProfile.VSyncPreset", value: "true", reason: "sync"),
                ]
            ),
            document: cheapDocument,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make this run smoother"
        )
        #expect(cheapProposal.changes.isEmpty)
        #expect(cheapProposal.summary.contains("already at that end"))

        let emptyQuality = tmp.appending(path: "empty-quality.xml")
        try """
        <?xml version="1.0"?>
        <GamerProfile>
          <quality ResolutionQuality="" TextureQuality="ultrahigh" />
        </GamerProfile>
        """.write(to: emptyQuality, atomically: true, encoding: .utf8)
        let emptyDocument = try GameSettingsCodec.load(from: emptyQuality)
        let emptyProposal = ChatTuningEngine.validatedProposal(
            model: ChatTuningModelProposal(
                summary: "Raise resolution quality.",
                changes: [ChatTuningModelChange(key: "quality.ResolutionQuality", value: "high", reason: "looks")]
            ),
            document: emptyDocument,
            profile: nil,
            unifiedMemoryGB: 64,
            request: "make it look better"
        )
        #expect(!emptyProposal.changes.contains(where: { $0.key.contains("ResolutionQuality") }))
        #expect(emptyProposal.rejected.contains(where: { $0.code == "EMPTY_CURRENT" }))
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

        let outside = FileManager.default.temporaryDirectory.appending(path: "fallacy-not-a-game-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let stray = outside.appending(path: "config.ini")
        try bo3INI.write(to: stray, atomically: true, encoding: .utf8)
        let strayRead = try await call("settings_read", ["path": stray.path], id: 7)
        #expect(strayRead.0)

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

    @Test("Game catalog skips ordinary apps and keeps a game even when settings are missing")
    func catalogListsGamesOnlyAndKeepsMissingSettings() throws {
        let tmp = try makeTempDir("catalog")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let apps = tmp.appending(path: "Applications")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        try writeApp(at: apps.appending(path: "Notes.app"), category: "public.app-category.productivity")
        try writeApp(at: apps.appending(path: "Beach Game.app"), category: "public.app-category.games")

        let games = GameCatalog.categorizedGameApps(home: tmp)
        #expect(!games.contains(where: { $0.title == "Notes" }))
        #expect(games.contains(where: { $0.title == "Beach Game" && $0.configPaths.isEmpty }))

        let steamapps = tmp.appending(path: "Library/Application Support/Steam/steamapps")
        try FileManager.default.createDirectory(at: steamapps.appending(path: "common/Half-Life 2"), withIntermediateDirectories: true)
        try """
        "AppState"
        {
        	"appid"		"220"
        	"name"		"Half-Life 2"
        	"installdir"		"Half-Life 2"
        }
        """.write(to: steamapps.appending(path: "appmanifest_220.acf"), atomically: true, encoding: .utf8)
        try """
        "AppState"
        {
        	"appid"		"228980"
        	"name"		"Steamworks Common Redistributables"
        	"installdir"		"Steamworks Shared"
        }
        """.write(to: steamapps.appending(path: "appmanifest_228980.acf"), atomically: true, encoding: .utf8)
        let steam = GameCatalog.steamGames(home: tmp)
        #expect(steam.contains(where: { $0.title == "Half-Life 2" }))
        #expect(!steam.contains(where: { $0.title.contains("Redistributable") }))

        let dupes = GameCatalog.deduplicated([
            DiscoveredGame(id: "a", title: "Far Cry 6", profileID: nil, sourceKind: .nativeMac, rootPath: "/tmp/a", configPaths: [], isWritable: true),
            DiscoveredGame(id: "b", title: "Far Cry 6", profileID: nil, sourceKind: .nativeMac, rootPath: "/tmp/b", configPaths: ["/tmp/b/gamerprofile.xml"], isWritable: true),
        ])
        #expect(dupes.count == 1)
        #expect(dupes[0].configPaths.contains("/tmp/b/gamerprofile.xml"))
        let prefixes = GameCatalog.deduplicated([
            DiscoveredGame(id: "fc6-home", title: "Far Cry 6", profileID: nil, sourceKind: .standalonePrefix, rootPath: "/tmp/fc6-home", configPaths: [], registryPath: "/tmp/fc6-home/system.reg", isWritable: true),
            DiscoveredGame(id: "fc6-gptk", title: "Far Cry 6", profileID: nil, sourceKind: .standalonePrefix, rootPath: "/tmp/fc6-gptk", configPaths: [], registryPath: "/tmp/fc6-gptk/system.reg", isWritable: true),
            DiscoveredGame(id: "fc6-native", title: "Far Cry 6", profileID: nil, sourceKind: .nativeMac, rootPath: "/tmp/fc6-native", configPaths: [], isWritable: true),
        ])
        #expect(prefixes.count == 3)
        #expect(Set(prefixes.compactMap(\.registryPath)) == Set(["/tmp/fc6-home/system.reg", "/tmp/fc6-gptk/system.reg"]))
        #expect(GameCatalog.titleFromSettingsPath("/tmp/steamapps/common/Half-Life 2/hl1/videoconfig_mac.cfg") == "Half-Life 2")
        #expect(GameCatalog.shouldSkipSettingsPath("/tmp/Steam/Steam.AppBundle/Steam/Contents/MacOS/steamapps/content/app_220/depot_221/hl2/cfg/config_default.cfg"))
    }

    @Test("Graphics settings files rank ahead of bindings, and relevant nested keys stay in the prompt")
    func prefersGraphicsFilesAndRelevantKeys() throws {
        let tmp = try makeTempDir("rank")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let video = tmp.appending(path: "videoconfig_mac.cfg")
        let bindings = tmp.appending(path: "bindings_0.cfg")
        try """
        "videoconfig"
        {
        	"MotionBlur"		"1"
        	"mat_vsync"		"1"
        }
        """.write(to: video, atomically: true, encoding: .utf8)
        try "bind \"w\" \"+forward\"\n".write(to: bindings, atomically: true, encoding: .utf8)
        #expect(GameSettingsLocator.graphicsScore(path: video.path, readable: true) > GameSettingsLocator.graphicsScore(path: bindings.path, readable: true))
        let liveProfile = tmp.appending(path: "My Games/Far Cry 6/gamerprofile.xml")
        let preserved = tmp.appending(path: "Preserved Test Profile/prefix/drive_c/users/player/Documents/My Games/Far Cry 6/gamerprofile.xml")
        try FileManager.default.createDirectory(at: liveProfile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: preserved.deletingLastPathComponent(), withIntermediateDirectories: true)
        let profileXML = """
        <?xml version="1.0"?>
        <GamerProfile>
          <RenderProfile MotionBlur="1" FOV="100" />
        </GamerProfile>
        """
        try profileXML.write(to: liveProfile, atomically: true, encoding: .utf8)
        try profileXML.write(to: preserved, atomically: true, encoding: .utf8)
        #expect(GameSettingsLocator.graphicsScore(path: liveProfile.path, readable: true) > GameSettingsLocator.graphicsScore(path: preserved.path, readable: true))

        let xmlURL = tmp.appending(path: "gamerprofile.xml")
        try """
        <?xml version="1.0"?>
        <GamerProfile>
          <RenderProfile MotionBlur="1" FOV="100" MasterVolume="80" />
        </GamerProfile>
        """.write(to: xmlURL, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: xmlURL)
        let selected = ChatTuningEngine.relevantEntries(document: document, request: "make it look better")
        #expect(selected.contains(where: { $0.key == "RenderProfile.MotionBlur" }))
        #expect(selected.contains(where: { $0.key == "MotionBlur" }))
        let prompt = ChatTuningEngine.buildPrompt(
            request: "make this run smoother",
            document: document,
            snapshot: HardwareProbe.capture(includeBookmarkedOS28Audit: false),
            profile: nil,
            conversation: [ChatTuningTurn(request: "make it look better", summary: "Raised quality.", changes: ["MotionBlur Auto->On"])]
        )
        #expect(prompt.contains("make this run smoother"))
        #expect(prompt.contains("RECENT CONVERSATION FOR THIS GAME"))
        #expect(prompt.contains("MotionBlur"))
        #expect(ChatTuningEngine.instructions.contains("make this run smoother"))
    }

    @Test("INI files with sections stay INI and keep section-qualified keys")
    func detectsSectionedINIBeforeCFG() throws {
        let tmp = try makeTempDir("gus")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "GameUserSettings.ini")
        try """
        [/Script/Engine.GameUserSettings]
        ResolutionSizeX=1920
        FullscreenMode=1

        [ScalabilityGroups]
        sg.ShadowQuality=2
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        #expect(document.format == .ini)
        #expect(document.entries.contains(where: { $0.key == "/Script/Engine.GameUserSettings.ResolutionSizeX" || $0.key == "ResolutionSizeX" }))
        #expect(document.entries.contains(where: { $0.key.contains("ShadowQuality") }))
        let patched = try GameSettingsCodec.patch(document: document, updates: ["sg.ShadowQuality": "1"])
        #expect(patched.contains("sg.ShadowQuality=1") || patched.contains("sg.ShadowQuality = 1"))
        #expect(patched.contains("ResolutionSizeX=1920"))
    }

    @Test("JSON 0 and 1 stay numbers")
    func jsonZeroIsNotBoolean() throws {
        let tmp = try makeTempDir("jsonnum")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "settings.json")
        try #"{"quality":1,"enabled":true,"graphics":{"motionBlur":true}}"#.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        #expect(document.entries.first(where: { $0.key == "quality" })?.value == "1")
        #expect(document.entries.first(where: { $0.key == "quality" })?.kind == .integer)
        #expect(document.entries.first(where: { $0.key == "enabled" })?.value == "true")
        let selected = ChatTuningEngine.relevantEntries(document: document, request: "make it look better")
        #expect(selected.contains(where: { $0.key == "graphics.motionBlur" }))
    }

    @Test("Named XML Attr settings keep their own names")
    func namedAttrXMLDoesNotCollapse() throws {
        let tmp = try makeTempDir("kcdattr")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "attributes.xml")
        try """
        <?xml version="1.0"?>
        <Attributes>
          <Attr name="r_TexturesStreamPoolSize" value="512" />
          <Attr name="r_MotionBlur" value="1" />
        </Attributes>
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        #expect(document.entries.contains(where: { $0.key == "r_TexturesStreamPoolSize" && $0.value == "512" }))
        #expect(document.entries.contains(where: { $0.key == "r_MotionBlur" && $0.value == "1" }))
        #expect(!document.entries.contains(where: { $0.key == "Attr" }))
        let patched = try GameSettingsCodec.patch(document: document, updates: ["r_MotionBlur": "0"])
        #expect(patched.contains(#"name="r_MotionBlur" value="0""#))
        #expect(patched.contains(#"name="r_TexturesStreamPoolSize" value="512""#))
    }

    @Test("Repeated KeyValues keys do not crash validation")
    func duplicateKeyValuesAreSafe() throws {
        let tmp = try makeTempDir("kv")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = tmp.appending(path: "config.cfg")
        try """
        "config"
        {
          "setting.mat_vsync" "1"
          "VideoConfig"
          {
            "setting.mat_vsync" "0"
          }
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: url)
        #expect(document.entries.filter { $0.key == "setting.mat_vsync" }.count == 1)
        let report = GameSettingsValidator.validate(document: document, updates: ["setting.mat_vsync": "1"])
        #expect(report.rejected.isEmpty)
        let patched = try GameSettingsCodec.patch(document: document, updates: ["setting.mat_vsync": "0"])
        #expect(patched.contains(#""setting.mat_vsync" "0""#))
    }

    @Test("RDR2 DLSS invariant uses the current file values")
    func rdr2InvariantReadsCurrentDocument() throws {
        let tmp = try makeTempDir("rdr2dlss")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let xmlURL = tmp.appending(path: "system.xml")
        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <rage__fwuiSystemSettingsCollection>
          <graphics>
            <dlssIndex value="1" />
            <dlssQuality value="2" />
          </graphics>
        </rage__fwuiSystemSettingsCollection>
        """.write(to: xmlURL, atomically: true, encoding: .utf8)
        let document = try GameSettingsCodec.load(from: xmlURL)
        let snapshot = HardwareProbe.capture(includeBookmarkedOS28Audit: false)
        let profile = try #require(WorkbenchCatalog.profiles(for: snapshot).first(where: { $0.id == "rdr2" }))
        let report = GameSettingsValidator.validate(
            document: document,
            updates: ["dlssIndex": "0"],
            profile: profile
        )
        #expect(report.rejected.contains(where: { $0.code == "RDR2_DLSS_BLACK_VIEWPORT" }))
    }

    @Test("Backup snapshots stay listable when the game ID contains a path")
    func pathGameIDsRemainListable() throws {
        let tmp = try makeTempDir("backup")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appending(path: "config.ini")
        try bo3INI.write(to: config, atomically: true, encoding: .utf8)
        let store = BackupStore(rootURL: tmp.appending(path: "Backups"))
        let snap = try store.createSnapshot(
            gameID: "native-/tmp/example/Call of Duty",
            gameTitle: "Call of Duty Black Ops III",
            files: [config],
            reason: "test"
        )
        #expect(!snap.id.contains("/"))
        #expect(store.listSnapshots().contains(where: { $0.id == snap.id }))
    }

    private func writeApp(at url: URL, category: String) throws {
        let contents = url.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>CFBundleName</key>
          <string>\(url.deletingPathExtension().lastPathComponent)</string>
          <key>LSApplicationCategoryType</key>
          <string>\(category)</string>
        </dict>
        </plist>
        """
        try plist.write(to: contents.appending(path: "Info.plist"), atomically: true, encoding: .utf8)
    }
}
