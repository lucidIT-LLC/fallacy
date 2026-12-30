import Foundation
import Testing
@testable import FallacyKit

@Suite("OSS fixtures, privacy, and license")
struct M5HardeningAndStoreKitTests {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("DemoFixtures provides deterministic M5 Max + LG ULTRAGEAR+ + all 5 launch games")
    func demoFixturesCompleteness() {
        let snap = DemoFixtures.hardwareSnapshot()
        #expect(snap.silicon.chipName.contains("M5 Max"))
        #expect(snap.displays.first?.name == "LG ULTRAGEAR+")
        #expect(snap.displays.first?.edidMaxLuminanceNits == 603.7)
        #expect(snap.controllers.first?.vendorID == 0x054C)
        #expect(snap.controllers.first?.productID == 0x0CE6)
        #expect(snap.os28Summary.scannedBundles == 5)
        #expect(snap.os28Summary.os28ReadyCount == 4)
        #expect(snap.os28Summary.rosettaBlockedCount == 1)
        #expect(snap.isSandboxed == false)

        let games = DemoFixtures.discoveredGames()
        #expect(games.count == 6)
        let profileIDs = Set(games.compactMap(\.profileID))
        #expect(profileIDs == Set(["rdr2", "kcd1", "bg3-mac", "cyberpunk-mac", "nms-mac"]))
        #expect(games.contains(where: { $0.sourceKind == .masContainer && !$0.isWritable }))

        let audits = DemoFixtures.auditReports()
        #expect(audits.count == 5)
        #expect(audits.filter { $0.readiness.isReady }.count == 4)
        #expect(audits.filter { $0.readiness == .rosettaBlocked }.count == 1)

        let snapshots = DemoFixtures.snapshots()
        #expect(snapshots.count == 2)
        #expect(snapshots[0].files.first?.sha256?.count == 64)
        #expect(snapshots[1].files.first?.existedBeforePatch == false)
    }

    @Test("PrivacyInfo.xcprivacy and Fallacy-Info.plist declare no tracking and no non-exempt encryption")
    func privacyPlists() throws {
        let privacyURL = repoRoot.appendingPathComponent("App/PrivacyInfo.xcprivacy")
        let privacyData = try Data(contentsOf: privacyURL)
        let privacyPlist = try #require(PropertyListSerialization.propertyList(from: privacyData, format: nil) as? [String: Any])
        #expect((privacyPlist["NSPrivacyTracking"] as? Bool) == false)
        #expect((privacyPlist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)

        let infoURL = repoRoot.appendingPathComponent("App/Fallacy-Info.plist")
        let infoData = try Data(contentsOf: infoURL)
        let infoPlist = try #require(PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any])
        #expect((infoPlist["ITSAppUsesNonExemptEncryption"] as? Bool) == false)
        #expect(infoPlist["NSAppTransportSecurity"] == nil)

        let entitlements = try String(contentsOf: repoRoot.appendingPathComponent("App/Fallacy/Fallacy.entitlements"), encoding: .utf8)
        #expect(!entitlements.contains("com.apple.security.app-sandbox"))
        #expect(!FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent("App/Fallacy.storekit").path))
        #expect(!FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent("docs/APP-STORE-REVIEW.md").path))
        #expect(!FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent("App/ExportOptions-AppStoreConnect.plist").path))
    }

    @Test("MIT license, credit, and trademark notes are present")
    func legalTrademarkAndLicense() throws {
        #expect(FallacyLegal.trademarkLine == "o-MATIC™ is a trademark of lucidIT LLC.")
        #expect(FallacyLegal.creditLine.contains("Jimmy Walker"))
        #expect(FallacyLegal.creditLine.contains("o-MATIC"))
        #expect(FallacyLegal.productTrademarkLine.contains("Forks need their own name"))
        #expect(!FallacyLegal.trademarkLine.contains("o-MATIC.ai"))
        #expect(FallacyLegal.productURL.absoluteString == "https://www.o-matic.ai/fallacy/")
        #expect(FallacyLegal.privacyPolicyURL.absoluteString == "https://www.o-matic.ai/privacy-policy/")
        #expect(FallacyLegal.supportURL.absoluteString == "https://www.o-matic.ai/support/")

        let license = try String(contentsOf: repoRoot.appendingPathComponent("LICENSE"), encoding: .utf8)
        #expect(license.contains("MIT License"))
        #expect(license.contains("Copyright (c) 2026 lucidIT LLC"))
        #expect(license.contains("o-MATIC™ is a trademark of lucidIT LLC."))
        #expect(license.contains("Fallacy"))
        #expect(license.contains("Forks"))

        let readme = try String(contentsOf: repoRoot.appendingPathComponent("README.md"), encoding: .utf8)
        #expect(readme.contains("MIT"))
        #expect(readme.contains("Red Dead Redemption 2"))
        #expect(readme.contains("--mcp"))
        #expect(readme.contains("build/Build/Products/Release/Fallacy.app"))
        #expect(readme.contains("does not need an Apple Developer team ID"))
        #expect(readme.contains("Tune Chat"))
        #expect(readme.contains("Apple Intelligence"))
        #expect(readme.contains("settings_locate"))
        #expect(!readme.contains("StoreKit"))
        #expect(!readme.contains("$24.99"))
        #expect(!readme.contains("one-time Pro"))
        #expect(!readme.contains("All features in this app are unlocked"))
        #expect(!readme.contains("not an App Store sandbox grant"))
        #expect(!readme.contains("credentials exist"))
        #expect(!readme.contains("The profiles and fixture tests were built from Mac Studio testing"))
    }
}
