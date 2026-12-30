import Foundation
import Testing
@testable import FallacyKit

@Suite("M1 Telemetry, ControllerProbe & OS28 MachOAuditor")
struct M1TelemetryAndAuditTests {

    private static let arm64MachO = Data([0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01])
    private static let x86MachO = Data([0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x01])
    private static var fatUniversalMachO: Data {
        var d = Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x02])
        d.append(contentsOf: [0x01, 0x00, 0x00, 0x07] + [UInt8](repeating: 0, count: 16))
        d.append(contentsOf: [0x01, 0x00, 0x00, 0x0C] + [UInt8](repeating: 0, count: 16))
        return d
    }

    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fallacy-m1-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeBinary(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    @Test("ControllerProbe identifies Sony DualSense/DS4 as needing winebus XInput triad, Xbox as native OK")
    func controllerProbeClassification() {
        #expect(ControllerProbe.classifyNeedsWinebusFix(vendorID: 0x054C, productID: 0x0CE6, name: "DualSense Wireless Controller") == true)
        #expect(ControllerProbe.classifyNeedsWinebusFix(vendorID: 0x054C, productID: 0x0DF2, name: "DualSense Edge") == true)
        #expect(ControllerProbe.classifyNeedsWinebusFix(vendorID: 0x054C, productID: 0x09CC, name: "DUALSHOCK 4") == true)
        #expect(ControllerProbe.classifyNeedsWinebusFix(vendorID: 0x045E, productID: 0x0B13, name: "Xbox Wireless Controller") == false)
        #expect(ControllerProbe.friendlyModelName(vendorID: 0x054C, productID: 0x0CE6, fallback: "HID") == "Sony DualSense")
        #expect(ControllerProbe.friendlyModelName(vendorID: 0x045E, productID: 0x0B13, fallback: "HID") == "Xbox Wireless Controller")
    }

    @Test("MachOAuditor classifies pure arm64 native app bundle as os28ReadyNative")
    func auditPureArm64NativeBundle() throws {
        let tmp = try makeTempDir("native")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let app = tmp.appending(path: "Wolfenstein The New Order.app")
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/MacOS/Wolfenstein"))

        let report = MachOAuditor.auditAppBundle(at: app)
        #expect(report.readiness == .os28ReadyNative)
        #expect(report.arm64BinaryCount == 1)
        #expect(report.x86OnlyBinaryCount == 0)
        #expect(report.entries.first?.role == .launcher)
    }

    @Test("MachOAuditor classifies ARM64EC + FEX + D3DMetal bundle as os28ReadyARM64EC")
    func auditARM64ECFEXBundle() throws {
        let tmp = try makeTempDir("arm64ec")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let app = tmp.appending(path: "RDR2 ARM64.app")
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/MacOS/LaunchRDR2"))
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/Resources/Wine/bin/wine"))
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/Resources/Wine/lib/libarm64ecfex.so"))
        try writeBinary(Self.fatUniversalMachO, to: app.appending(path: "Contents/Frameworks/D3DMetal.framework/D3DMetal"))
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/Resources/DXMT/winemetal.so"))

        let report = MachOAuditor.auditAppBundle(at: app)
        #expect(report.readiness == .os28ReadyARM64EC)
        #expect(report.arm64BinaryCount == 4)
        #expect(report.universalBinaryCount == 1)
        #expect(report.x86OnlyBinaryCount == 0)
        #expect(report.graphicsLayer == "D3DMetal + DXMT")
    }

    @Test("MachOAuditor classifies static recomp GameData x86_64 binary as read-only asset (no false Rosetta blocker)")
    func auditStaticRecompBundle() throws {
        let tmp = try makeTempDir("recomp")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let app = tmp.appending(path: "BO3 Mac.app")
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/MacOS/BO3MacLauncher"))
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/MacOS/bo3_loader"))
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/Frameworks/libbo3_recomp.dylib"))
        try writeBinary(Self.x86MachO, to: app.appending(path: "Contents/Resources/GameData/CoDBlkOps3_Exe"))

        let report = MachOAuditor.auditAppBundle(at: app)
        #expect(report.readiness == .os28ReadyStaticRecomp)
        #expect(report.readiness.isReady == true)
        #expect(report.x86OnlyBinaryCount == 0)
        #expect(report.readOnlyAssetCount == 1)
        let assetEntry = report.entries.first(where: { $0.relativePath.contains("CoDBlkOps3_Exe") })
        #expect(assetEntry?.role == .readOnlyAsset)
        #expect(assetEntry?.isRosettaBlocker == false)
    }

    @Test("MachOAuditor flags x86_64-only Wine runtime as rosettaBlocked with exact offending paths")
    func auditRosettaBlockedBundle() throws {
        let tmp = try makeTempDir("rosetta")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let app = tmp.appending(path: "Legacy Wine Game.app")
        try writeBinary(Self.arm64MachO, to: app.appending(path: "Contents/MacOS/LaunchGame"))
        try writeBinary(Self.x86MachO, to: app.appending(path: "Contents/Resources/Wine/bin/wine"))
        try writeBinary(Self.x86MachO, to: app.appending(path: "Contents/Resources/Wine/bin/wineserver"))

        let report = MachOAuditor.auditAppBundle(at: app)
        #expect(report.readiness == .rosettaBlocked)
        #expect(report.x86OnlyBinaryCount == 2)
        #expect(report.x86OnlyPaths.contains("Contents/Resources/Wine/bin/wine"))
        #expect(report.x86OnlyPaths.contains("Contents/Resources/Wine/bin/wineserver"))
    }

    @Test("MachOAuditor audits CrossOver bottle cxbottle.conf for ARM64 vs x86_64")
    func auditCrossOverBottle() throws {
        let tmp = try makeTempDir("cxbottle")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let armBottle = tmp.appending(path: "FarCry6")
        try FileManager.default.createDirectory(at: armBottle, withIntermediateDirectories: true)
        try """
        [Bottle]
        "WineArch" = "arm64"
        [EnvironmentVariables]
        "CX_GRAPHICS_BACKEND" = "d3dmetal"
        "WINEMSYNC" = "1"
        """.write(to: armBottle.appending(path: "cxbottle.conf"), atomically: true, encoding: .utf8)

        let report = MachOAuditor.auditAppBundle(at: armBottle)
        #expect(report.readiness == .os28ReadyARM64EC)
        #expect(report.graphicsLayer == "CrossOver D3DMetal")
        #expect(report.syncRuntime == "WINEMSYNC=1")
    }
}
