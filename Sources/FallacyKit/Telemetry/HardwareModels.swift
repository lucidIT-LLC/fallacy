import Foundation

public struct SiliconTelemetry: Codable, Sendable, Equatable {
    public let machineModel: String
    public let chipName: String
    public let architecture: String
    public let totalCPUCores: Int
    public let perfLevel0Name: String
    public let perfLevel0Cores: Int
    public let perfLevel1Name: String
    public let perfLevel1Cores: Int
    public let gpuName: String
    public let gpuCoreCount: Int?
    public let unifiedMemoryBytes: UInt64
    public let recommendedMaxWorkingSetBytes: UInt64
    public let hasUnifiedMemory: Bool
    public let metalTier: String
    public let supportsMetalFX: Bool
    public let macOSVersion: String

    public init(
        machineModel: String = "Mac",
        chipName: String,
        architecture: String,
        totalCPUCores: Int,
        perfLevel0Name: String,
        perfLevel0Cores: Int,
        perfLevel1Name: String,
        perfLevel1Cores: Int,
        gpuName: String,
        gpuCoreCount: Int?,
        unifiedMemoryBytes: UInt64,
        recommendedMaxWorkingSetBytes: UInt64,
        hasUnifiedMemory: Bool,
        metalTier: String,
        supportsMetalFX: Bool,
        macOSVersion: String
    ) {
        self.machineModel = machineModel
        self.chipName = chipName
        self.architecture = architecture
        self.totalCPUCores = totalCPUCores
        self.perfLevel0Name = perfLevel0Name
        self.perfLevel0Cores = perfLevel0Cores
        self.perfLevel1Name = perfLevel1Name
        self.perfLevel1Cores = perfLevel1Cores
        self.gpuName = gpuName
        self.gpuCoreCount = gpuCoreCount
        self.unifiedMemoryBytes = unifiedMemoryBytes
        self.recommendedMaxWorkingSetBytes = recommendedMaxWorkingSetBytes
        self.hasUnifiedMemory = hasUnifiedMemory
        self.metalTier = metalTier
        self.supportsMetalFX = supportsMetalFX
        self.macOSVersion = macOSVersion
    }

    public var unifiedMemoryGB: Int {
        Int((Double(unifiedMemoryBytes) / 1_073_741_824.0).rounded())
    }

    public var recommendedVRAMGB: Double {
        ((Double(recommendedMaxWorkingSetBytes) / 1_073_741_824.0) * 10).rounded() / 10
    }

    public var compactChipLabel: String {
        chipName.replacingOccurrences(of: "Apple ", with: "")
    }

    public var coreTopologyLabel: String {
        if let gpu = gpuCoreCount {
            return "\(totalCPUCores)C / \(gpu)G"
        }
        return "\(totalCPUCores)C"
    }
}

public struct DisplayEDIDTelemetry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayID: UInt32
    public let isMain: Bool
    public let name: String
    public let manufacturerID: String?
    public let yearOfManufacture: Int?
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let logicalWidth: Int
    public let logicalHeight: Int
    public let backingScaleFactor: Double
    public let activeRefreshHz: Double
    public let supportsVRR: Bool
    public let minRefreshHz: Double?
    public let maxRefreshHz: Double?
    public let supportsPQEOTF: Bool
    public let supportsHDRStaticMetadata: Bool
    public let supportsHDR10Plus: Bool
    public let supportsBT2020RGB: Bool
    public let edidMaxLuminanceNits: Double?
    public let edidMaxFrameAverageNits: Double?
    public let edidMinLuminanceNits: Double?
    public let potentialEDRHeadroom: Double?
    public let currentEDRHeadroom: Double?

    public init(
        id: String,
        displayID: UInt32,
        isMain: Bool,
        name: String,
        manufacturerID: String?,
        yearOfManufacture: Int? = nil,
        pixelWidth: Int,
        pixelHeight: Int,
        logicalWidth: Int,
        logicalHeight: Int,
        backingScaleFactor: Double,
        activeRefreshHz: Double,
        supportsVRR: Bool,
        minRefreshHz: Double?,
        maxRefreshHz: Double?,
        supportsPQEOTF: Bool,
        supportsHDRStaticMetadata: Bool,
        supportsHDR10Plus: Bool,
        supportsBT2020RGB: Bool = false,
        edidMaxLuminanceNits: Double?,
        edidMaxFrameAverageNits: Double?,
        edidMinLuminanceNits: Double?,
        potentialEDRHeadroom: Double?,
        currentEDRHeadroom: Double?
    ) {
        self.id = id
        self.displayID = displayID
        self.isMain = isMain
        self.name = name
        self.manufacturerID = manufacturerID
        self.yearOfManufacture = yearOfManufacture
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
        self.backingScaleFactor = backingScaleFactor
        self.activeRefreshHz = activeRefreshHz
        self.supportsVRR = supportsVRR
        self.minRefreshHz = minRefreshHz
        self.maxRefreshHz = maxRefreshHz
        self.supportsPQEOTF = supportsPQEOTF
        self.supportsHDRStaticMetadata = supportsHDRStaticMetadata
        self.supportsHDR10Plus = supportsHDR10Plus
        self.supportsBT2020RGB = supportsBT2020RGB
        self.edidMaxLuminanceNits = edidMaxLuminanceNits
        self.edidMaxFrameAverageNits = edidMaxFrameAverageNits
        self.edidMinLuminanceNits = edidMinLuminanceNits
        self.potentialEDRHeadroom = potentialEDRHeadroom
        self.currentEDRHeadroom = currentEDRHeadroom
    }

    public var resolutionLabel: String {
        "\(pixelWidth)\u{00D7}\(pixelHeight)"
    }

    public var refreshRateInt: Int {
        Int(activeRefreshHz.rounded())
    }

    public var vrrRangeLabel: String? {
        guard supportsVRR, let lo = minRefreshHz, let hi = maxRefreshHz, hi > lo else { return nil }
        return "\(Int(lo.rounded()))\u{2013}\(Int(hi.rounded())) Hz VRR"
    }

    public var hdrFormatLabel: String {
        if supportsPQEOTF && supportsHDRStaticMetadata {
            return supportsHDR10Plus ? "HDR10+ / PQ" : "HDR10 PQ"
        }
        if supportsPQEOTF { return "PQ HDR" }
        if (potentialEDRHeadroom ?? 1.0) > 1.05 { return "EDR" }
        return "SDR"
    }

    /// Rounded calibration target for game HDR peak nits sliders (nearest 50 nits near EDID ceiling).
    public var recommendedGameHDRPeakNits: Int? {
        guard let maxNits = edidMaxLuminanceNits, maxNits >= 200 else { return nil }
        return Int((maxNits / 50.0).rounded()) * 50
    }
}

public struct ControllerTelemetry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let vendorID: Int?
    public let productID: Int?
    public let transport: String
    public let source: String
    public let isExtendedGamepad: Bool
    public let needsWinebusXInputFix: Bool

    public init(
        id: String,
        name: String,
        vendorID: Int?,
        productID: Int?,
        transport: String,
        source: String,
        isExtendedGamepad: Bool,
        needsWinebusXInputFix: Bool
    ) {
        self.id = id
        self.name = name
        self.vendorID = vendorID
        self.productID = productID
        self.transport = transport
        self.source = source
        self.isExtendedGamepad = isExtendedGamepad
        self.needsWinebusXInputFix = needsWinebusXInputFix
    }

    public var vidPidLabel: String? {
        guard let v = vendorID, let p = productID else { return nil }
        return String(format: "%04X:%04X", v, p)
    }
}

public struct OS28FleetSummary: Codable, Sendable, Equatable {
    public let scannedBundles: Int
    public let os28ReadyCount: Int
    public let rosettaBlockedCount: Int
    public let selfBundleStatus: OS28Readiness

    public init(
        scannedBundles: Int,
        os28ReadyCount: Int,
        rosettaBlockedCount: Int,
        selfBundleStatus: OS28Readiness
    ) {
        self.scannedBundles = scannedBundles
        self.os28ReadyCount = os28ReadyCount
        self.rosettaBlockedCount = rosettaBlockedCount
        self.selfBundleStatus = selfBundleStatus
    }
}

public enum MachineHeadroom: String, Codable, Sendable, Equatable {
    case constrained
    case balanced
    case ample
}

public struct MachineStateTelemetry: Codable, Sendable, Equatable {
    public let thermalState: String
    public let isLowPowerModeEnabled: Bool
    public let powerSource: String
    public let headroom: MachineHeadroom

    public init(
        thermalState: String,
        isLowPowerModeEnabled: Bool,
        powerSource: String,
        headroom: MachineHeadroom
    ) {
        self.thermalState = thermalState
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.powerSource = powerSource
        self.headroom = headroom
    }

    public static let unknown = MachineStateTelemetry(
        thermalState: "unknown",
        isLowPowerModeEnabled: false,
        powerSource: "unknown",
        headroom: .balanced
    )

    public var compactLabel: String {
        let power = isLowPowerModeEnabled ? "Low Power" : powerSource
        return "\(thermalState) · \(power) · \(headroom.rawValue)"
    }
}

public struct HardwareSnapshot: Codable, Sendable, Equatable {
    public let capturedAt: Date
    public let isSandboxed: Bool
    public let silicon: SiliconTelemetry
    public let displays: [DisplayEDIDTelemetry]
    public let controllers: [ControllerTelemetry]
    public let os28Summary: OS28FleetSummary
    public let machineState: MachineStateTelemetry

    public init(
        capturedAt: Date = .now,
        isSandboxed: Bool = false,
        silicon: SiliconTelemetry,
        displays: [DisplayEDIDTelemetry],
        controllers: [ControllerTelemetry],
        os28Summary: OS28FleetSummary,
        machineState: MachineStateTelemetry = .unknown
    ) {
        self.capturedAt = capturedAt
        self.isSandboxed = isSandboxed
        self.silicon = silicon
        self.displays = displays
        self.controllers = controllers
        self.os28Summary = os28Summary
        self.machineState = machineState
    }

    public var primaryDisplay: DisplayEDIDTelemetry? {
        displays.first(where: \.isMain) ?? displays.first
    }

    public func replacingOS28Summary(_ summary: OS28FleetSummary) -> HardwareSnapshot {
        HardwareSnapshot(
            capturedAt: capturedAt,
            isSandboxed: isSandboxed,
            silicon: silicon,
            displays: displays,
            controllers: controllers,
            os28Summary: summary,
            machineState: machineState
        )
    }
}
