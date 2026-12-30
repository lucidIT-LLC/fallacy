import Foundation

/// Deterministic seeded fixtures used strictly under `--demo-screenshots` for headless testing
/// — zero live user game files are ever read or written.
public enum DemoFixtures {
    public static func hardwareSnapshot() -> HardwareSnapshot {
        let silicon = SiliconTelemetry(
            machineModel: "Mac17,14",
            chipName: "Apple M5 Max",
            architecture: "arm64",
            totalCPUCores: 18,
            perfLevel0Name: "Super",
            perfLevel0Cores: 6,
            perfLevel1Name: "Performance",
            perfLevel1Cores: 12,
            gpuName: "Apple M5 Max",
            gpuCoreCount: 40,
            unifiedMemoryBytes: 64 * 1024 * 1024 * 1024,
            recommendedMaxWorkingSetBytes: UInt64(51.8 * 1024 * 1024 * 1024),
            hasUnifiedMemory: true,
            metalTier: "Metal 4",
            supportsMetalFX: true,
            macOSVersion: "macOS 27.4"
        )

        let display = DisplayEDIDTelemetry(
            id: "demo-display-1",
            displayID: 1,
            isMain: true,
            name: "LG ULTRAGEAR+",
            manufacturerID: "GSM",
            yearOfManufacture: 2025,
            pixelWidth: 3440,
            pixelHeight: 1440,
            logicalWidth: 3440,
            logicalHeight: 1440,
            backingScaleFactor: 1.0,
            activeRefreshHz: 144.0,
            supportsVRR: true,
            minRefreshHz: 48.0,
            maxRefreshHz: 240.0,
            supportsPQEOTF: true,
            supportsHDRStaticMetadata: true,
            supportsHDR10Plus: false,
            supportsBT2020RGB: true,
            edidMaxLuminanceNits: 603.7,
            edidMaxFrameAverageNits: 276.8,
            edidMinLuminanceNits: 0.0001,
            potentialEDRHeadroom: 3.2,
            currentEDRHeadroom: 2.0
        )

        let controller = ControllerTelemetry(
            id: "demo-dualsense",
            name: "DualSense Wireless Controller",
            vendorID: 0x054C,
            productID: 0x0CE6,
            transport: "Bluetooth",
            source: "IOHIDDevice",
            isExtendedGamepad: true,
            needsWinebusXInputFix: true
        )

        let summary = OS28FleetSummary(
            scannedBundles: 5,
            os28ReadyCount: 4,
            rosettaBlockedCount: 1,
            selfBundleStatus: .os28ReadyNative
        )

        return HardwareSnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_798_416_000),
            isSandboxed: false,
            silicon: silicon,
            displays: [display],
            controllers: [controller],
            os28Summary: summary,
            machineState: MachineStateTelemetry(
                thermalState: "nominal",
                isLowPowerModeEnabled: false,
                powerSource: "AC Power",
                headroom: .ample
            )
        )
    }

    public static func auditReports() -> [AppBundleAuditReport] {
        [
            AppBundleAuditReport(
                id: "demo-audit-rdr2",
                bundleName: "Red Dead Redemption 2 (ARM64).app",
                path: "/Users/demo/Applications/Red Dead Redemption 2 (ARM64).app",
                readiness: .os28ReadyARM64EC,
                graphicsLayer: "D3DMetal 4",
                syncRuntime: "WINEMSYNC",
                arm64BinaryCount: 104,
                universalBinaryCount: 6,
                x86OnlyBinaryCount: 0,
                readOnlyAssetCount: 0,
                x86OnlyPaths: [],
                entries: [
                    BinaryAuditEntry(relativePath: "Contents/SharedSupport/wine/bin/wine", sliceKind: .arm64, role: .wineRuntime, isRosettaBlocker: false),
                    BinaryAuditEntry(relativePath: "Contents/SharedSupport/wine/lib/wine/aarch64-unix/ntdll.so", sliceKind: .arm64, role: .wineRuntime, isRosettaBlocker: false),
                    BinaryAuditEntry(relativePath: "Contents/SharedSupport/wine/lib/wine/aarch64-windows/xtajit64.dll", sliceKind: .arm64, role: .wineRuntime, isRosettaBlocker: false),
                    BinaryAuditEntry(relativePath: "Contents/Frameworks/D3DMetal.framework/D3DMetal", sliceKind: .universal, role: .graphicsLayer, isRosettaBlocker: false),
                ],
                advisory: "Pure arm64 Wine + ARM64EC/FEX + D3DMetal 4 — zero Rosetta dependency."
            ),
            AppBundleAuditReport(
                id: "demo-audit-bo3",
                bundleName: "BO3 Mac.app",
                path: "/Users/demo/Applications/BO3 Mac.app",
                readiness: .os28ReadyStaticRecomp,
                graphicsLayer: "Native Metal",
                syncRuntime: nil,
                arm64BinaryCount: 12,
                universalBinaryCount: 0,
                x86OnlyBinaryCount: 0,
                readOnlyAssetCount: 1,
                x86OnlyPaths: [],
                entries: [
                    BinaryAuditEntry(relativePath: "Contents/MacOS/bo3_loader", sliceKind: .arm64, role: .staticRecomp, isRosettaBlocker: false),
                    BinaryAuditEntry(relativePath: "Contents/Frameworks/libbo3_recomp.dylib", sliceKind: .arm64, role: .staticRecomp, isRosettaBlocker: false),
                    BinaryAuditEntry(relativePath: "Contents/Resources/GameData/CoDBlkOps3_Exe", sliceKind: .x86_64, role: .readOnlyAsset, isRosettaBlocker: false),
                ],
                advisory: "Static arm64 recompiler; GameData x86_64 image classified as read-only asset (zero Rosetta blocker)."
            ),
            AppBundleAuditReport(
                id: "demo-audit-bg3",
                bundleName: "Baldur's Gate 3.app",
                path: "/Users/demo/Library/Application Support/Steam/steamapps/common/Baldurs Gate 3/Baldur's Gate 3.app",
                readiness: .os28ReadyNative,
                graphicsLayer: "Native Metal",
                syncRuntime: nil,
                arm64BinaryCount: 28,
                universalBinaryCount: 4,
                x86OnlyBinaryCount: 0,
                readOnlyAssetCount: 0,
                x86OnlyPaths: [],
                entries: [
                    BinaryAuditEntry(relativePath: "Contents/MacOS/Baldur's Gate 3", sliceKind: .arm64, role: .launcher, isRosettaBlocker: false),
                ],
                advisory: "Native Apple Silicon Metal bundle — macOS 28 ready."
            ),
            AppBundleAuditReport(
                id: "demo-audit-kcd1",
                bundleName: "Kingdom Come Deliverance (Hadron).app",
                path: "/Users/demo/Applications/Kingdom Come Deliverance (Hadron).app",
                readiness: .os28ReadyARM64EC,
                graphicsLayer: "DXMT / Metal",
                syncRuntime: "Hadron inproc_sync",
                arm64BinaryCount: 64,
                universalBinaryCount: 2,
                x86OnlyBinaryCount: 0,
                readOnlyAssetCount: 0,
                x86OnlyPaths: [],
                entries: [
                    BinaryAuditEntry(relativePath: "Contents/MacOS/hadron-launcher", sliceKind: .arm64, role: .launcher, isRosettaBlocker: false),
                    BinaryAuditEntry(relativePath: "Contents/SharedSupport/wine/lib/libarm64ecfex.so", sliceKind: .arm64, role: .wineRuntime, isRosettaBlocker: false),
                ],
                advisory: "ARM64EC + FEX with Hadron inproc_sync — macOS 28 ready."
            ),
            AppBundleAuditReport(
                id: "demo-audit-rosetta",
                bundleName: "RDR2 Legacy Wrapper (Rosetta).app",
                path: "/Users/demo/Applications/RDR2 Legacy Wrapper (Rosetta).app",
                readiness: .rosettaBlocked,
                graphicsLayer: "D3DMetal (x86_64 Wine)",
                syncRuntime: "WINEMSYNC",
                arm64BinaryCount: 1,
                universalBinaryCount: 0,
                x86OnlyBinaryCount: 19,
                readOnlyAssetCount: 0,
                x86OnlyPaths: ["Contents/SharedSupport/wine/bin/wine64", "Contents/SharedSupport/wine/bin/wineserver"],
                entries: [
                    BinaryAuditEntry(relativePath: "Contents/SharedSupport/wine/bin/wine64", sliceKind: .x86_64, role: .wineRuntime, isRosettaBlocker: true),
                    BinaryAuditEntry(relativePath: "Contents/SharedSupport/wine/bin/wineserver", sliceKind: .x86_64, role: .wineRuntime, isRosettaBlocker: true),
                ],
                advisory: "19 x86_64-only Wine binaries require Rosetta 2; migrate via Path A ARM64EC + FEX."
            ),
        ]
    }

    public static func discoveredGames() -> [DiscoveredGame] {
        [
            DiscoveredGame(
                id: "demo-rdr2",
                title: "Red Dead Redemption 2",
                profileID: "rdr2",
                sourceKind: .crossOverBottle,
                rootPath: "/Users/demo/Library/Application Support/CrossOver/Bottles/RDR2-ARM64",
                configPaths: ["/Users/demo/Library/Application Support/CrossOver/Bottles/RDR2-ARM64/drive_c/users/demo/Documents/Rockstar Games/Red Dead Redemption 2/Settings/system.xml"],
                registryPath: "/Users/demo/Library/Application Support/CrossOver/Bottles/RDR2-ARM64/system.reg",
                bottleConfPath: "/Users/demo/Library/Application Support/CrossOver/Bottles/RDR2-ARM64/cxbottle.conf",
                isWritable: true,
                isHadronInprocSync: false,
                os28Readiness: .os28ReadyARM64EC
            ),
            DiscoveredGame(
                id: "demo-kcd1",
                title: "Kingdom Come: Deliverance",
                profileID: "kcd1",
                sourceKind: .standalonePrefix,
                rootPath: "/Users/demo/Applications/Kingdom Come Deliverance (Hadron).app/Contents/SharedSupport/prefix",
                configPaths: ["/Users/demo/Applications/Kingdom Come Deliverance (Hadron).app/Contents/SharedSupport/prefix/drive_c/Games/KCD/user.cfg"],
                registryPath: "/Users/demo/Applications/Kingdom Come Deliverance (Hadron).app/Contents/SharedSupport/prefix/system.reg",
                bottleConfPath: nil,
                isWritable: true,
                isHadronInprocSync: true,
                os28Readiness: .os28ReadyARM64EC
            ),
            DiscoveredGame(
                id: "demo-bg3",
                title: "Baldur's Gate 3 (Mac)",
                profileID: "bg3-mac",
                sourceKind: .nativeMac,
                rootPath: "/Users/demo/Documents/Larian Studios/Baldur's Gate 3",
                configPaths: ["/Users/demo/Documents/Larian Studios/Baldur's Gate 3/graphicSettings.lsx"],
                isWritable: true,
                os28Readiness: .os28ReadyNative
            ),
            DiscoveredGame(
                id: "demo-cp2077",
                title: "Cyberpunk 2077 (Mac Steam/GOG)",
                profileID: "cyberpunk-mac",
                sourceKind: .nativeMac,
                rootPath: "/Users/demo/Library/Application Support/CD Projekt Red/Cyberpunk 2077",
                configPaths: ["/Users/demo/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json"],
                isWritable: true,
                os28Readiness: .os28ReadyNative
            ),
            DiscoveredGame(
                id: "demo-nms",
                title: "No Man's Sky (Mac)",
                profileID: "nms-mac",
                sourceKind: .nativeMac,
                rootPath: "/Users/demo/Library/Application Support/HelloGames/NMS",
                configPaths: ["/Users/demo/Library/Application Support/HelloGames/NMS/TKGRAPHICSSETTINGS.MXML"],
                isWritable: true,
                os28Readiness: .os28ReadyNative
            ),
            DiscoveredGame(
                id: "demo-mas-re4",
                title: "Resident Evil 4 (Mac App Store)",
                profileID: nil,
                sourceKind: .masContainer,
                rootPath: "/Users/demo/Library/Containers/com.capcom.re4/Data",
                configPaths: [],
                isWritable: false,
                readOnlyReason: "Mac App Store sandboxed container — hardware guidance only.",
                os28Readiness: .os28ReadyNative
            ),
        ]
    }

    public static func snapshots() -> [BackupSnapshot] {
        [
            BackupSnapshot(
                id: "20261227-141022-rdr2",
                gameID: "rdr2",
                gameTitle: "Red Dead Redemption 2",
                createdAt: Date(timeIntervalSince1970: 1_798_412_400),
                reason: "Apply Native Purity preset (EDID 600 nits, 144 Hz, AF=4, MSAA=0)",
                files: [
                    BackupFileRecord(
                        originalPath: "/Users/demo/Library/Application Support/CrossOver/Bottles/RDR2-ARM64/drive_c/users/demo/Documents/Rockstar Games/Red Dead Redemption 2/Settings/system.xml",
                        backupFilename: "0-system.xml",
                        sha256: "e8f2a9c4b1709d4d2c7a4e1098a3b2c5d4e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0",
                        byteCount: 4821,
                        existedBeforePatch: true
                    ),
                ]
            ),
            BackupSnapshot(
                id: "20261227-135210-kcd1",
                gameID: "kcd1",
                gameTitle: "Kingdom Come: Deliverance",
                createdAt: Date(timeIntervalSince1970: 1_798_411_330),
                reason: "Unified Memory Fix (r_TexturesStreamPoolSize=6144 init user.cfg)",
                files: [
                    BackupFileRecord(
                        originalPath: "/Users/demo/Applications/Kingdom Come Deliverance (Hadron).app/Contents/SharedSupport/prefix/drive_c/Games/KCD/user.cfg",
                        backupFilename: nil,
                        sha256: nil,
                        byteCount: 0,
                        existedBeforePatch: false
                    ),
                ]
            ),
        ]
    }
}
