import Foundation
import Darwin
import Metal
import CoreGraphics
import IOKit
import IOKit.ps
import AppKit

/// Pure-Swift live Apple Silicon, Metal, IOKit EDID, and HID/GameController hardware probe.
/// Uses read-only kernel sysctls, Metal, CoreGraphics, and IOKit registry properties — zero subprocesses.
public enum HardwareProbe {
    public static func capture(
        bookmarks: LibraryRootStore = LibraryRootStore(),
        includeBookmarkedOS28Audit: Bool = true
    ) -> HardwareSnapshot {
        let silicon = probeSilicon()
        let displays = probeDisplays()
        let controllers = ControllerProbe.probe()
        let os28 = probeOS28Summary(bookmarks: bookmarks, includeBookmarks: includeBookmarkedOS28Audit)
        let machineState = probeMachineState(silicon: silicon)
        return HardwareSnapshot(
            capturedAt: .now,
            isSandboxed: false,
            silicon: silicon,
            displays: displays,
            controllers: controllers,
            os28Summary: os28,
            machineState: machineState
        )
    }

    public static func probeMachineState(silicon: SiliconTelemetry) -> MachineStateTelemetry {
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "nominal"
        case .fair: thermal = "fair"
        case .serious: thermal = "serious"
        case .critical: thermal = "critical"
        @unknown default: thermal = "unknown"
        }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let powerSource = readPowerSource()
        let headroom = classifyHeadroom(
            silicon: silicon,
            thermalState: thermal,
            isLowPowerModeEnabled: lowPower
        )
        return MachineStateTelemetry(
            thermalState: thermal,
            isLowPowerModeEnabled: lowPower,
            powerSource: powerSource,
            headroom: headroom
        )
    }

    public static func classifyHeadroom(
        silicon: SiliconTelemetry,
        thermalState: String,
        isLowPowerModeEnabled: Bool
    ) -> MachineHeadroom {
        if isLowPowerModeEnabled || thermalState == "serious" || thermalState == "critical" {
            return .constrained
        }
        if silicon.unifiedMemoryGB < 16 || (silicon.gpuCoreCount ?? 8) <= 8 && silicon.unifiedMemoryGB < 24 {
            return .constrained
        }
        if silicon.unifiedMemoryGB >= 32, thermalState == "nominal" || thermalState == "fair" {
            return .ample
        }
        return .balanced
    }

    private static func readPowerSource() -> String {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String?,
              !type.isEmpty else {
            return "unknown"
        }
        return type
    }

    // MARK: Silicon & Metal

    public static func probeSilicon() -> SiliconTelemetry {
        let machineModel = sysctlString("hw.model") ?? "Mac"
        let brand = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let totalCores = sysctlInt("hw.ncpu") ?? ProcessInfo.processInfo.processorCount
        let p0Name = sysctlString("hw.perflevel0.name") ?? "Performance"
        let p0Cores = sysctlInt("hw.perflevel0.physicalcpu") ?? totalCores
        let p1Name = sysctlString("hw.perflevel1.name") ?? "Efficiency"
        let p1Cores = sysctlInt("hw.perflevel1.physicalcpu") ?? 0
        let memBytes = sysctlUInt64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory

        let device = MTLCreateSystemDefaultDevice()
        let gpuName = device?.name ?? brand
        let workingSet = device?.recommendedMaxWorkingSetSize ?? 0
        let unified = device?.hasUnifiedMemory ?? true
        let gpuCores = readIOKitGPUCoreCount()

        let metalTier: String
        let supportsMetalFX: Bool
        if let device {
            if device.supportsFamily(.metal4) {
                metalTier = "Metal 4"
            } else if device.supportsFamily(.metal3) {
                metalTier = "Metal 3"
            } else {
                metalTier = "Metal 2"
            }
            supportsMetalFX = device.supportsFamily(.apple7)
        } else {
            metalTier = "Unavailable"
            supportsMetalFX = false
        }

        let os = ProcessInfo.processInfo.operatingSystemVersion
        let osString = "macOS \(os.majorVersion).\(os.minorVersion)\(os.patchVersion > 0 ? ".\(os.patchVersion)" : "")"

        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif

        return SiliconTelemetry(
            machineModel: machineModel,
            chipName: brand,
            architecture: arch,
            totalCPUCores: totalCores,
            perfLevel0Name: p0Name,
            perfLevel0Cores: p0Cores,
            perfLevel1Name: p1Name,
            perfLevel1Cores: p1Cores,
            gpuName: gpuName,
            gpuCoreCount: gpuCores,
            unifiedMemoryBytes: memBytes,
            recommendedMaxWorkingSetBytes: workingSet,
            hasUnifiedMemory: unified,
            metalTier: metalTier,
            supportsMetalFX: supportsMetalFX,
            macOSVersion: osString
        )
    }

    // MARK: Displays & Read-Only IOKit EDID

    struct IOKitDisplayEDID {
        let productName: String?
        let manufacturerID: String?
        let yearOfManufacture: Int?
        let supportsVRR: Bool
        let minRefreshHz: Double?
        let maxRefreshHz: Double?
        let supportsPQEOTF: Bool
        let supportsHDRStaticMetadata: Bool
        let supportsHDR10Plus: Bool
        let supportsBT2020RGB: Bool
        let maxLuminanceNits: Double?
        let maxFrameAverageNits: Double?
        let minLuminanceNits: Double?
    }

    public static func probeDisplays() -> [DisplayEDIDTelemetry] {
        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        if displayCount > 0 {
            CGGetActiveDisplayList(displayCount, &ids, &displayCount)
        } else {
            // A sleeping display drops out of the active list but stays online.
            CGGetOnlineDisplayList(0, nil, &displayCount)
            ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
            if displayCount > 0 {
                CGGetOnlineDisplayList(displayCount, &ids, &displayCount)
            }
        }

        let iokitEDIDs = readIOKitDisplayAttributes()
        let nsScreenMeta = readNSScreenEDRMetadata()

        var results: [DisplayEDIDTelemetry] = []
        for (idx, displayID) in ids.enumerated() {
            let isMain = CGDisplayIsMain(displayID) != 0
            let mode = CGDisplayCopyDisplayMode(displayID)
            let pixelW = mode?.pixelWidth ?? Int(CGDisplayPixelsWide(displayID))
            let pixelH = mode?.pixelHeight ?? Int(CGDisplayPixelsHigh(displayID))
            let logicalW = mode?.width ?? pixelW
            let logicalH = mode?.height ?? pixelH
            let scale = logicalW > 0 ? Double(pixelW) / Double(logicalW) : 1.0
            let screenInfo = nsScreenMeta[displayID]

            var activeHz = mode?.refreshRate ?? 0
            if activeHz <= 0, let nsHz = screenInfo?.maxFPS, nsHz > 0 {
                activeHz = Double(nsHz)
            }
            if activeHz <= 0 { activeHz = 60.0 }

            let matchedEDID: IOKitDisplayEDID? = {
                if let localized = screenInfo?.localizedName {
                    if let byName = iokitEDIDs.first(where: {
                        guard let pn = $0.productName else { return false }
                        return localized.localizedCaseInsensitiveContains(pn) || pn.localizedCaseInsensitiveContains(localized)
                    }) {
                        return byName
                    }
                }
                if idx < iokitEDIDs.count { return iokitEDIDs[idx] }
                return iokitEDIDs.first
            }()

            let displayName = matchedEDID?.productName
                ?? screenInfo?.localizedName
                ?? (isMain ? "Main Display" : "Display \(idx + 1)")

            let supportsVRR = matchedEDID?.supportsVRR ?? screenInfo?.supportsVRR ?? false
            let minHz = matchedEDID?.minRefreshHz ?? screenInfo?.minVRRHz
            let maxHz = matchedEDID?.maxRefreshHz ?? screenInfo?.maxVRRHz

            results.append(DisplayEDIDTelemetry(
                id: "display-\(displayID)",
                displayID: displayID,
                isMain: isMain,
                name: displayName,
                manufacturerID: matchedEDID?.manufacturerID,
                yearOfManufacture: matchedEDID?.yearOfManufacture,
                pixelWidth: pixelW,
                pixelHeight: pixelH,
                logicalWidth: logicalW,
                logicalHeight: logicalH,
                backingScaleFactor: (scale * 100).rounded() / 100,
                activeRefreshHz: (activeHz * 10).rounded() / 10,
                supportsVRR: supportsVRR,
                minRefreshHz: minHz.map { ($0 * 10).rounded() / 10 },
                maxRefreshHz: maxHz.map { ($0 * 10).rounded() / 10 },
                supportsPQEOTF: matchedEDID?.supportsPQEOTF ?? false,
                supportsHDRStaticMetadata: matchedEDID?.supportsHDRStaticMetadata ?? false,
                supportsHDR10Plus: matchedEDID?.supportsHDR10Plus ?? false,
                supportsBT2020RGB: matchedEDID?.supportsBT2020RGB ?? false,
                edidMaxLuminanceNits: (matchedEDID?.maxLuminanceNits).map { ($0 * 10).rounded() / 10 },
                edidMaxFrameAverageNits: (matchedEDID?.maxFrameAverageNits).map { ($0 * 10).rounded() / 10 },
                edidMinLuminanceNits: (matchedEDID?.minLuminanceNits).map { ($0 * 10000).rounded() / 10000 },
                potentialEDRHeadroom: (screenInfo?.potentialEDR).map { ($0 * 100).rounded() / 100 },
                currentEDRHeadroom: (screenInfo?.currentEDR).map { ($0 * 100).rounded() / 100 }
            ))
        }
        return results
    }

    private struct ScreenEDRMeta {
        let localizedName: String
        let maxFPS: Int
        let potentialEDR: Double
        let currentEDR: Double
        let supportsVRR: Bool
        let minVRRHz: Double?
        let maxVRRHz: Double?
    }

    private static func readNSScreenEDRMetadata() -> [CGDirectDisplayID: ScreenEDRMeta] {
        guard Thread.isMainThread else { return [:] }
        var map: [CGDirectDisplayID: ScreenEDRMeta] = [:]
        for screen in NSScreen.screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let displayID = CGDirectDisplayID(num.uint32Value)
            let minInterval = screen.minimumRefreshInterval
            let maxInterval = screen.maximumRefreshInterval
            let vrr = minInterval > 0 && maxInterval > minInterval + 0.0005
            let maxVRR = minInterval > 0 ? 1.0 / minInterval : nil
            let minVRR = maxInterval > 0 ? 1.0 / maxInterval : nil
            map[displayID] = ScreenEDRMeta(
                localizedName: screen.localizedName,
                maxFPS: screen.maximumFramesPerSecond,
                potentialEDR: Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue),
                currentEDR: Double(screen.maximumExtendedDynamicRangeColorComponentValue),
                supportsVRR: vrr,
                minVRRHz: minVRR,
                maxVRRHz: maxVRR
            )
        }
        return map
    }

    private static func readIOKitDisplayAttributes() -> [IOKitDisplayEDID] {
        let serviceClasses = ["IOMobileFramebufferShim", "AppleCLCD2"]
        var found: [IOKitDisplayEDID] = []
        var seenNames: Set<String> = []

        for className in serviceClasses {
            var iterator: io_iterator_t = 0
            let kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator)
            guard kr == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }

            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                guard let prop = IORegistryEntryCreateCFProperty(
                    service,
                    "DisplayAttributes" as CFString,
                    kCFAllocatorDefault,
                    0
                )?.takeRetainedValue() as? [String: Any] else {
                    continue
                }

                let productAttrs = prop["ProductAttributes"] as? [String: Any]
                let productName = productAttrs?["ProductName"] as? String
                let manufacturerID = productAttrs?["ManufacturerID"] as? String
                let yearOfManufacture = (productAttrs?["YearOfManufacture"] as? NSNumber)?.intValue
                let dedupKey = "\(productName ?? "")|\(manufacturerID ?? "")|\(prop["PortID"] ?? 0)"
                guard seenNames.insert(dedupKey).inserted else { continue }

                let supportsVRR = (prop["SupportsVariableRefreshRate"] as? Bool) ?? false
                let minVRRFixed = (prop["MinimumVariableRefreshRate"] as? NSNumber)?.doubleValue
                let maxVRRFixed = (prop["MaximumVariableRefreshRate"] as? NSNumber)?.doubleValue
                let minHz: Double? = {
                    if let f = minVRRFixed, f > 0 { return f / 65536.0 }
                    return (prop["MinimumRefreshRate"] as? NSNumber)?.doubleValue
                }()
                let maxHz: Double? = {
                    if let f = maxVRRFixed, f > 0 { return f / 65536.0 }
                    return (prop["MaximumRefreshRate"] as? NSNumber)?.doubleValue
                }()

                let supportsPQ = (prop["SupportsPQEOTF"] as? Bool) ?? false
                let supportsHDRStatic = (prop["SupportsHDRStaticMetadataType1"] as? Bool) ?? false
                let supportsHDR10Plus = (prop["SupportsHDR10Plus"] as? Bool) ?? false
                let bt2020RGB = ((prop["SupportsBT2020RGB"] as? NSNumber)?.intValue ?? 0) > 0

                let lum = prop["Luminance"] as? [String: Any]
                let maxLum = (lum?["Max"] as? NSNumber).map { $0.doubleValue / 65536.0 }
                let avgLum = (lum?["MaxFrameAverage"] as? NSNumber).map { $0.doubleValue / 65536.0 }
                let minLum = (lum?["Min"] as? NSNumber).map { $0.doubleValue / 65536.0 }

                found.append(IOKitDisplayEDID(
                    productName: productName,
                    manufacturerID: manufacturerID,
                    yearOfManufacture: yearOfManufacture,
                    supportsVRR: supportsVRR,
                    minRefreshHz: minHz,
                    maxRefreshHz: maxHz,
                    supportsPQEOTF: supportsPQ,
                    supportsHDRStaticMetadata: supportsHDRStatic,
                    supportsHDR10Plus: supportsHDR10Plus,
                    supportsBT2020RGB: bt2020RGB,
                    maxLuminanceNits: maxLum,
                    maxFrameAverageNits: avgLum,
                    minLuminanceNits: minLum
                ))
            }
            if !found.isEmpty { break }
        }
        return found
    }

    // MARK: OS28 Summary

    private static func probeOS28Summary(bookmarks: LibraryRootStore, includeBookmarks: Bool) -> OS28FleetSummary {
        let selfAudit = MachOAuditor.auditAppBundle(at: Bundle.main.bundleURL)
        guard includeBookmarks else {
            return OS28FleetSummary(
                scannedBundles: 0,
                os28ReadyCount: 0,
                rosettaBlockedCount: 0,
                selfBundleStatus: selfAudit.readiness
            )
        }

        var scanned = 0
        var ready = 0
        var blocked = 0
        for path in bookmarks.libraryRootPaths {
            let rootURL = URL(fileURLWithPath: path)
            let reports = MachOAuditor.scanDirectoryForAppBundles(at: rootURL, maxDepth: 2)
            for report in reports {
                scanned += 1
                if report.readiness == .rosettaBlocked {
                    blocked += 1
                } else {
                    ready += 1
                }
            }
        }

        return OS28FleetSummary(
            scannedBundles: scanned,
            os28ReadyCount: ready,
            rosettaBlockedCount: blocked,
            selfBundleStatus: selfAudit.readiness
        )
    }

    // MARK: Low-Level Kernel Helpers

    private static func readIOKitGPUCoreCount() -> Int? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AGXAccelerator"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            if let val = IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let count = (val as? NSNumber)?.intValue, count > 0 {
                return count
            }
        }
        return nil
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
}
