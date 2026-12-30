import Foundation

public enum GPUImpactLevel: String, Codable, Sendable, Equatable {
    case negligible = "Negligible"
    case low = "Low"
    case medium = "Medium"
    case heavyCliff = "Heavy Cliff"

    /// Visual micro-meter fill level from 1 (Negligible) to 4 (Heavy Cliff).
    public var meterBars: Int {
        switch self {
        case .negligible: 1
        case .low: 2
        case .medium: 3
        case .heavyCliff: 4
        }
    }
}

public enum GameRuntimeKind: String, Codable, Sendable, Equatable {
    case portedD3DMetal = "Ported · D3DMetal 4"
    case portedHadron = "Ported · Hadron"
    case nativeMac = "Native Mac · Metal"
}

public enum ProfilePatchFormat: String, Codable, Sendable, Equatable {
    case rdr2XML = "XML"
    case cryEngineCFG = "CryEngine CFG"
    case lsxXML = "LSX XML"
    case cyberpunkJSON = "JSON"
    case mxml = "MXML"
}

public struct DiffLine: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case context
        case removed
        case added
    }

    public let id: String
    public let kind: Kind
    public let text: String

    public init(id: String, kind: Kind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

public struct TuningKnob: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let section: String
    public let title: String
    public let configKey: String
    public let options: [String]
    public let baselineValue: String
    public var currentValue: String
    public let gpuImpact: GPUImpactLevel
    public let impactNote: String
    public let why: String
    public let guardNote: String?
    public let lineTemplate: String

    public init(
        id: String,
        section: String,
        title: String,
        configKey: String,
        options: [String],
        baselineValue: String,
        currentValue: String,
        gpuImpact: GPUImpactLevel,
        impactNote: String,
        why: String,
        guardNote: String? = nil,
        lineTemplate: String
    ) {
        self.id = id
        self.section = section
        self.title = title
        self.configKey = configKey
        self.options = options
        self.baselineValue = baselineValue
        self.currentValue = currentValue
        self.gpuImpact = gpuImpact
        self.impactNote = impactNote
        self.why = why
        self.guardNote = guardNote
        self.lineTemplate = lineTemplate
    }

    public var isModified: Bool { currentValue != baselineValue }

    public func renderedLine(for value: String) -> String {
        lineTemplate.replacingOccurrences(of: "{value}", with: value)
    }
}

public struct TuningPreset: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let overrides: [String: String]
    public let isCustomFork: Bool

    public init(
        id: String,
        name: String,
        subtitle: String,
        overrides: [String: String],
        isCustomFork: Bool = false
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.overrides = overrides
        self.isCustomFork = isCustomFork
    }
}

public struct GameTuningProfile: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let shortTitle: String
    public let runtimeKind: GameRuntimeKind
    public let configFileName: String
    public let patchFormat: ProfilePatchFormat
    public var configFormat: String { patchFormat.rawValue }
    public let validationSummary: String
    public var presets: [TuningPreset]
    public var knobs: [TuningKnob]

    public init(
        id: String,
        title: String,
        shortTitle: String? = nil,
        runtimeKind: GameRuntimeKind,
        configFileName: String,
        patchFormat: ProfilePatchFormat,
        validationSummary: String,
        presets: [TuningPreset],
        knobs: [TuningKnob]
    ) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle ?? title
        self.runtimeKind = runtimeKind
        self.configFileName = configFileName
        self.patchFormat = patchFormat
        self.validationSummary = validationSummary
        self.presets = presets
        self.knobs = knobs
    }

    public var sections: [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for knob in knobs where seen.insert(knob.section).inserted {
            ordered.append(knob.section)
        }
        return ordered
    }

    public var modifiedKnobs: [TuningKnob] {
        knobs.filter(\.isModified)
    }

    public var pendingDiffLines: [DiffLine] {
        var lines: [DiffLine] = []
        for knob in knobs where knob.isModified {
            lines.append(DiffLine(id: "\(knob.id)-rem", kind: .removed, text: knob.renderedLine(for: knob.baselineValue)))
            lines.append(DiffLine(id: "\(knob.id)-add", kind: .added, text: knob.renderedLine(for: knob.currentValue)))
        }
        return lines
    }

    public mutating func apply(preset: TuningPreset) {
        for index in knobs.indices {
            if let override = preset.overrides[knobs[index].id] {
                knobs[index].currentValue = override
            }
        }
    }

    @discardableResult
    public mutating func resetKnob(id knobID: String) -> Bool {
        guard let idx = knobs.firstIndex(where: { $0.id == knobID }) else { return false }
        knobs[idx].currentValue = knobs[idx].baselineValue
        return true
    }

    public mutating func resetAll() {
        for index in knobs.indices {
            knobs[index].currentValue = knobs[index].baselineValue
        }
    }

    /// Forks the profile's current knob values into a named user preset.
    @discardableResult
    public mutating func forkCurrentAsPreset(named name: String, subtitle: String = "Custom forked preset") -> TuningPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Custom Fork \(presets.filter(\.isCustomFork).count + 1)" : trimmed
        var overrides: [String: String] = [:]
        for knob in knobs {
            overrides[knob.id] = knob.currentValue
        }
        let slug = finalName.lowercased().replacingOccurrences(of: " ", with: "-")
        let preset = TuningPreset(
            id: "fork-\(slug)-\(presets.count + 1)",
            name: finalName,
            subtitle: subtitle,
            overrides: overrides,
            isCustomFork: true
        )
        presets.append(preset)
        return preset
    }

    /// Expands current knob values into exact typed key/value pairs for the M2 file patchers.
    public func resolvedConfigUpdates() -> [String: String] {
        var updates: [String: String] = [:]
        for knob in knobs {
            if id == "rdr2" {
                switch knob.id {
                case "rdr2.refresh":
                    updates["refreshRateNumerator"] = "\(knob.currentValue)000"
                case "rdr2.dlss":
                    if knob.currentValue.hasPrefix("Off") {
                        updates["dlssIndex"] = "0"
                        updates["dlssQuality"] = "5"
                    } else if knob.currentValue.hasPrefix("Quality") {
                        updates["dlssIndex"] = "1"
                        updates["dlssQuality"] = "2"
                    } else if knob.currentValue.hasPrefix("Balanced") {
                        updates["dlssIndex"] = "1"
                        updates["dlssQuality"] = "1"
                    } else {
                        updates["dlssIndex"] = "0"
                        updates["dlssQuality"] = "5"
                    }
                case "rdr2.msaa":
                    updates["msaa"] = knob.currentValue
                    if knob.currentValue == "0" {
                        updates["reflectionMSAA"] = "0"
                        updates["fxaaEnabled"] = "false"
                    }
                case "rdr2.taa":
                    updates["taa"] = knob.currentValue
                    updates["sharpenIntensity"] = knob.currentValue == "kSettingLevel_High" ? "0.600000" : "0.400000"
                default:
                    updates[knob.configKey] = knob.currentValue
                }
            } else {
                updates[knob.configKey] = knob.currentValue
            }
        }
        return updates
    }
}

/// Builds all 5 V1 curated game profiles calibrated live against the detected Apple Silicon & display EDID.
public enum WorkbenchCatalog {
    public static func profiles(for snapshot: HardwareSnapshot) -> [GameTuningProfile] {
        let primary = snapshot.primaryDisplay
        let resLabel = primary?.resolutionLabel ?? "3440\u{00D7}1440"
        let hz = primary?.refreshRateInt ?? 144
        let edidPeak = primary?.edidMaxLuminanceNits
        let calibratedPeak = primary?.recommendedGameHDRPeakNits ?? 600
        let edidPeakDesc = edidPeak.map { String(format: "%.1f nits EDID", $0) } ?? "EDR fallback"
        let hdrPeakOptions = Array(Set(["300", "400", "500", "600", "800", "1000", "\(calibratedPeak)"]))
            .sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        let hzOptions = Array(Set(["60", "120", "144", "240", "\(hz)"]))
            .sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        let kcdDefaultPool = snapshot.silicon.unifiedMemoryGB >= 48 ? "6144" : "4096"
        let isUltrawide = (primary?.pixelWidth ?? 3440) * 9 > (primary?.pixelHeight ?? 1440) * 18

        // MARK: 1. Red Dead Redemption 2 (system.xml)
        let rdr2 = GameTuningProfile(
            id: "rdr2",
            title: "Red Dead Redemption 2",
            shortTitle: "RDR2",
            runtimeKind: .portedD3DMetal,
            configFileName: "system.xml",
            patchFormat: .rdr2XML,
            validationSummary: "XML well-formed \u{00B7} AF 0..4 & DLSS 0/5 guards OK",
            presets: [
                TuningPreset(
                    id: "native-purity",
                    name: "Native Purity",
                    subtitle: "Zero upscaling, 16x AF, EDID peak HDR, MSAA disabled, SSDO Low",
                    overrides: [
                        "rdr2.refresh": "\(hz)",
                        "rdr2.hdrPeak": "\(calibratedPeak)",
                        "rdr2.hdr10plus": primary?.supportsHDR10Plus == true ? "true" : "false",
                        "rdr2.af": "4",
                        "rdr2.msaa": "0",
                        "rdr2.taa": "kSettingLevel_High",
                        "rdr2.dlss": "Off (0 / q5)",
                        "rdr2.ssdo": "kSettingLevel_Low",
                        "rdr2.reflections": "kSettingLevel_High",
                        "rdr2.volumetrics": "kSettingLevel_High",
                        "rdr2.deepsurface": "kSettingLevel_Ultra",
                        "rdr2.waterSim": "2",
                        "rdr2.lodScale": "1.000000",
                        "rdr2.motionBlur": "false",
                    ]
                ),
                TuningPreset(
                    id: "smooth-vrr",
                    name: "\(hz) Hz VRR Smooth",
                    subtitle: "Maximizes VRR frame pacing by trimming reflections & volumetrics",
                    overrides: [
                        "rdr2.refresh": "\(hz)",
                        "rdr2.hdrPeak": "\(calibratedPeak)",
                        "rdr2.hdr10plus": "false",
                        "rdr2.af": "4",
                        "rdr2.msaa": "0",
                        "rdr2.taa": "kSettingLevel_Medium",
                        "rdr2.dlss": "Off (0 / q5)",
                        "rdr2.ssdo": "kSettingLevel_Low",
                        "rdr2.reflections": "kSettingLevel_Medium",
                        "rdr2.volumetrics": "kSettingLevel_Medium",
                        "rdr2.deepsurface": "kSettingLevel_High",
                        "rdr2.waterSim": "2",
                        "rdr2.lodScale": "1.000000",
                        "rdr2.motionBlur": "false",
                    ]
                ),
            ],
            knobs: [
                TuningKnob(
                    id: "rdr2.refresh",
                    section: "DISPLAY & HDR (EDID-CALIBRATED)",
                    title: "Refresh Rate Numerator",
                    configKey: "refreshRateNumerator",
                    options: hzOptions,
                    baselineValue: "60",
                    currentValue: "\(hz)",
                    gpuImpact: .negligible,
                    impactNote: "Matches active \(resLabel) mode",
                    why: "Locks RDR2's DX12 swapchain cadence to your live active display refresh rate (\(hz) Hz) so macOS VRR tracks frames cleanly without 60 Hz capping.",
                    guardNote: "Writes refreshRateNumerator=\(hz * 1000) to match active mode.",
                    lineTemplate: "<refreshRateNumerator value=\"{value}000\" />"
                ),
                TuningKnob(
                    id: "rdr2.hdrPeak",
                    section: "DISPLAY & HDR (EDID-CALIBRATED)",
                    title: "Game HDR Peak Brightness",
                    configKey: "hdrPeakBrightness",
                    options: hdrPeakOptions,
                    baselineValue: "300",
                    currentValue: "\(calibratedPeak)",
                    gpuImpact: .negligible,
                    impactNote: edidPeakDesc,
                    why: "Calibrates RDR2's PQ HDR10 tone-mapper ceiling directly to your display's live IOKit EDID peak luminance (\(edidPeakDesc)), avoiding clipped highlights or dim 300-nit defaults.",
                    guardNote: "Keep HDR10+ Gaming OFF on non-Samsung PQ HDR10 OLED displays.",
                    lineTemplate: "<hdrPeakBrightness value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.hdr10plus",
                    section: "DISPLAY & HDR (EDID-CALIBRATED)",
                    title: "HDR10+ Gaming",
                    configKey: "hdr10PlusGaming",
                    options: ["false", "true"],
                    baselineValue: "true",
                    currentValue: primary?.supportsHDR10Plus == true ? "true" : "false",
                    gpuImpact: .negligible,
                    impactNote: primary?.supportsHDR10Plus == true ? "EDID HDR10+" : "PQ HDR10 panel",
                    why: "Disables vendor-specific HDR10+ metadata handshakes when the display EDID reports standard PQ HDR10 static metadata.",
                    lineTemplate: "<hdr10PlusGaming value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.af",
                    section: "ANTI-ALIASING & SHARPENING",
                    title: "Anisotropic Filtering",
                    configKey: "anisotropicFiltering",
                    options: ["0", "1", "2", "3", "4"],
                    baselineValue: "2",
                    currentValue: "4",
                    gpuImpact: .negligible,
                    impactNote: "~0% GPU cost on Apple Silicon",
                    why: "Value 4 enables full 16x Anisotropic Filtering, sharpening roads, snow trails, and distant terrain textures with negligible cost on Apple Silicon unified memory.",
                    guardNote: "Engine enum is strictly 0..4 (4 = 16x). Never write literal 16.",
                    lineTemplate: "<anisotropicFiltering value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.msaa",
                    section: "ANTI-ALIASING & SHARPENING",
                    title: "MSAA",
                    configKey: "msaa",
                    options: ["0", "2", "4", "8"],
                    baselineValue: "2",
                    currentValue: "0",
                    gpuImpact: .heavyCliff,
                    impactNote: "-42% GPU time when Off",
                    why: "RDR2's deferred renderer relies on TAA for foliage and hair stability; enabling MSAA imposes a ~42% frame-time penalty under D3DMetal with worse shimmering.",
                    guardNote: "Automatically pairs reflectionMSAA=0 and fxaaEnabled=false when 0.",
                    lineTemplate: "<msaa value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.taa",
                    section: "ANTI-ALIASING & SHARPENING",
                    title: "TAA Quality (+0.60 Sharpen)",
                    configKey: "taa",
                    options: ["kSettingLevel_Off", "kSettingLevel_Medium", "kSettingLevel_High"],
                    baselineValue: "kSettingLevel_Medium",
                    currentValue: "kSettingLevel_High",
                    gpuImpact: .low,
                    impactNote: "Cleanest native foliage AA",
                    why: "High TAA paired with 0.60 sharpenIntensity resolves fine vegetation and distant geometry cleanly at native resolution without upscaler artifacts.",
                    lineTemplate: "<taa value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.dlss",
                    section: "ANTI-ALIASING & SHARPENING",
                    title: "DLSS / Upscaler State",
                    configKey: "dlssQuality",
                    options: ["Off (0 / q5)", "Quality (1 / q2)", "Balanced (1 / q1)"],
                    baselineValue: "Off (0 / q5)",
                    currentValue: "Off (0 / q5)",
                    gpuImpact: .medium,
                    impactNote: "Guarded against black viewport",
                    why: "On D3DMetal 4, writing dlssIndex=0 without resetting dlssQuality=5 (Off) produces a black 3D viewport while the HUD still renders.",
                    guardNote: "Strict invariant: dlssIndex=0 MUST pair with dlssQuality=5.",
                    lineTemplate: "<dlssIndex value=\"0\" /><dlssQuality value=\"5\" /> <!-- {value} -->"
                ),
                TuningKnob(
                    id: "rdr2.ssdo",
                    section: "SHADOWS, VOLUMETRICS & STREAMING",
                    title: "SSDO Resolution",
                    configKey: "ssdoResolution",
                    options: ["kSettingLevel_Low", "kSettingLevel_Medium"],
                    baselineValue: "kSettingLevel_Medium",
                    currentValue: "kSettingLevel_Low",
                    gpuImpact: .medium,
                    impactNote: "Avoids D3DMetal High AO cliff",
                    why: "RDR2's default Low SSDO resolution avoids excessive contact-shadow darkening and frame-time spikes observed on D3DMetal when forced to High.",
                    guardNote: "Never force ssdoResolution=kSettingLevel_High on D3DMetal.",
                    lineTemplate: "<ssdoResolution value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.reflections",
                    section: "SHADOWS, VOLUMETRICS & STREAMING",
                    title: "Reflection Quality",
                    configKey: "reflectionQuality",
                    options: ["kSettingLevel_Low", "kSettingLevel_Medium", "kSettingLevel_High", "kSettingLevel_Ultra"],
                    baselineValue: "kSettingLevel_Ultra",
                    currentValue: "kSettingLevel_High",
                    gpuImpact: .heavyCliff,
                    impactNote: "Ultra hits ~28% cliff",
                    why: "High keeps crisp water and window reflections while avoiding Ultra's sharp GPU frame-time cliff in Saint Denis and rainy scenes.",
                    lineTemplate: "<reflectionQuality value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.volumetrics",
                    section: "SHADOWS, VOLUMETRICS & STREAMING",
                    title: "Volumetrics Quality",
                    configKey: "volumetricsQuality",
                    options: ["kSettingLevel_Low", "kSettingLevel_Medium", "kSettingLevel_High", "kSettingLevel_Ultra"],
                    baselineValue: "kSettingLevel_Ultra",
                    currentValue: "kSettingLevel_High",
                    gpuImpact: .heavyCliff,
                    impactNote: "Clamped raymarch avoids stalls",
                    why: "High preserves god-rays and morning fog atmosphere without Ultra's raymarch sample explosion under DX12 translation.",
                    lineTemplate: "<volumetricsQuality value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.deepsurface",
                    section: "WORLD DETAIL & MOTION",
                    title: "Deep Surface (Snow/Mud)",
                    configKey: "deepsurfaceQuality",
                    options: ["kSettingLevel_Low", "kSettingLevel_Medium", "kSettingLevel_High", "kSettingLevel_Ultra"],
                    baselineValue: "kSettingLevel_High",
                    currentValue: "kSettingLevel_Ultra",
                    gpuImpact: .low,
                    impactNote: "Rich snow & mud deformation",
                    why: "Ultra enables full tessellated snow trails and hoofprints with minimal overhead on Apple Silicon's tile-based GPU.",
                    lineTemplate: "<deepsurfaceQuality value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.waterSim",
                    section: "WORLD DETAIL & MOTION",
                    title: "Water Physics Quality",
                    configKey: "waterSimulationQuality",
                    options: ["0", "1", "2", "3", "4"],
                    baselineValue: "3",
                    currentValue: "2",
                    gpuImpact: .heavyCliff,
                    impactNote: "Level 4 tanks river FPS",
                    why: "Level 2 keeps natural ripples around horses and boats without Level 4's severe CPU/GPU water physics cliff.",
                    lineTemplate: "<waterSimulationQuality value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.lodScale",
                    section: "WORLD DETAIL & MOTION",
                    title: "Geometry LOD Scale",
                    configKey: "lodScale",
                    options: ["0.750000", "1.000000"],
                    baselineValue: "0.750000",
                    currentValue: "1.000000",
                    gpuImpact: .low,
                    impactNote: "Full distant draw detail",
                    why: "Setting lodScale=1.00 eliminates mid-range pop-in on ridges and towns across ultrawide displays.",
                    lineTemplate: "<lodScale value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "rdr2.motionBlur",
                    section: "WORLD DETAIL & MOTION",
                    title: "Motion Blur",
                    configKey: "motionBlur",
                    options: ["false", "true"],
                    baselineValue: "true",
                    currentValue: "false",
                    gpuImpact: .low,
                    impactNote: "Crisp OLED camera pans",
                    why: "Disables camera smear so fast OLED pixel response stays razor-sharp during horseback combat.",
                    lineTemplate: "<motionBlur value=\"{value}\" />"
                ),
            ]
        )

        // MARK: 2. Kingdom Come: Deliverance (user.cfg)
        let kcd1 = GameTuningProfile(
            id: "kcd1",
            title: "Kingdom Come: Deliverance",
            shortTitle: "KCD 1",
            runtimeKind: .portedHadron,
            configFileName: "user.cfg",
            patchFormat: .cryEngineCFG,
            validationSummary: "Init-time user.cfg CVars valid \u{00B7} 32-bit VRAM wrap fixed",
            presets: [
                TuningPreset(
                    id: "kcd-m5",
                    name: "Unified Memory Fix",
                    subtitle: "Fixes CryEngine 3 32-bit VRAM wraparound on 64 GB Apple Silicon",
                    overrides: [
                        "kcd.streamPool": kcdDefaultPool,
                        "kcd.maxReqMB": "200",
                        "kcd.residencyTime": "120",
                        "kcd.residencyThrottle": "1.0",
                        "kcd.mipFading": "0",
                        "kcd.af": "16",
                        "kcd.ssdoHalfRes": "0",
                        "kcd.shadowsRes": "2048",
                        "kcd.shadowsPool": "8192",
                        "kcd.mergedMeshes": "32768",
                        "kcd.motionBlur": "0",
                    ]
                ),
                TuningPreset(
                    id: "kcd-showcase",
                    name: "Bohemia Showcase",
                    subtitle: "Maximum streaming pool & shadow memory for 64 GB+ unified rigs",
                    overrides: [
                        "kcd.streamPool": "8192",
                        "kcd.maxReqMB": "256",
                        "kcd.residencyTime": "180",
                        "kcd.residencyThrottle": "1.0",
                        "kcd.mipFading": "0",
                        "kcd.af": "16",
                        "kcd.ssdoHalfRes": "0",
                        "kcd.shadowsRes": "2048",
                        "kcd.shadowsPool": "8192",
                        "kcd.mergedMeshes": "32768",
                        "kcd.motionBlur": "0",
                    ]
                ),
            ],
            knobs: [
                TuningKnob(
                    id: "kcd.streamPool",
                    section: "CRYENGINE 3 INIT STREAMING",
                    title: "Texture Stream Pool (MB)",
                    configKey: "r_TexturesStreamPoolSize",
                    options: ["2048", "4096", "6144", "8192"],
                    baselineValue: "2048",
                    currentValue: kcdDefaultPool,
                    gpuImpact: .low,
                    impactNote: "Fixes 32-bit VRAM wraparound",
                    why: "CryEngine 3's 32-bit VRAM auto-detector wraps 64 GB unified RAM modulo 4096 MB and drops to Machine Class 2. Setting \(kcdDefaultPool) MB in user.cfg at engine init restores full texture residency.",
                    guardNote: "MUST load from user.cfg at init — runtime console cannot fix wraparound.",
                    lineTemplate: "r_TexturesStreamPoolSize = {value}"
                ),
                TuningKnob(
                    id: "kcd.maxReqMB",
                    section: "CRYENGINE 3 INIT STREAMING",
                    title: "Max Streaming Budget (MB/s)",
                    configKey: "r_TexturesStreamingMaxRequestedMB",
                    options: ["64", "128", "200", "256"],
                    baselineValue: "64",
                    currentValue: "200",
                    gpuImpact: .negligible,
                    impactNote: "Matches Apple NVMe + RAM",
                    why: "Raises per-frame texture streaming bandwidth to eliminate muddy mipmaps when galloping into Rattay.",
                    lineTemplate: "r_TexturesStreamingMaxRequestedMB = {value}"
                ),
                TuningKnob(
                    id: "kcd.residencyTime",
                    section: "CRYENGINE 3 INIT STREAMING",
                    title: "Texture Residency Time (s)",
                    configKey: "r_TexturesStreamingResidencyTime",
                    options: ["30", "60", "120", "180"],
                    baselineValue: "30",
                    currentValue: "120",
                    gpuImpact: .negligible,
                    impactNote: "Keeps town assets resident",
                    why: "Holds streamed mips in unified memory for 120 seconds instead of evicting them every camera turn.",
                    lineTemplate: "r_TexturesStreamingResidencyTime = {value}"
                ),
                TuningKnob(
                    id: "kcd.residencyThrottle",
                    section: "CRYENGINE 3 INIT STREAMING",
                    title: "Residency Throttle",
                    configKey: "r_TexturesStreamingResidencyThrottle",
                    options: ["0.5", "0.8", "1.0"],
                    baselineValue: "0.5",
                    currentValue: "1.0",
                    gpuImpact: .negligible,
                    impactNote: "Disables aggressive eviction",
                    why: "Setting 1.0 stops CryEngine from prematurely downsizing nearby textures when unified RAM is abundant.",
                    lineTemplate: "r_TexturesStreamingResidencyThrottle = {value}"
                ),
                TuningKnob(
                    id: "kcd.mipFading",
                    section: "CRYENGINE 3 INIT STREAMING",
                    title: "Texture Mip Fading",
                    configKey: "r_TexturesStreamingMipFading",
                    options: ["0", "1"],
                    baselineValue: "1",
                    currentValue: "0",
                    gpuImpact: .negligible,
                    impactNote: "Instant crisp mips",
                    why: "Disables slow cross-fade blurring when high-res mips arrive.",
                    lineTemplate: "r_TexturesStreamingMipFading = {value}"
                ),
                TuningKnob(
                    id: "kcd.af",
                    section: "CLARITY, SHADOWS & VEGETATION",
                    title: "Max Anisotropy",
                    configKey: "r_TexMaxAnisotropy",
                    options: ["4", "8", "16"],
                    baselineValue: "8",
                    currentValue: "16",
                    gpuImpact: .negligible,
                    impactNote: "Free road sharpness",
                    why: "Forces full 16x anisotropic filtering across cobblestone roads and timber walls.",
                    lineTemplate: "r_TexMaxAnisotropy = {value}"
                ),
                TuningKnob(
                    id: "kcd.ssdoHalfRes",
                    section: "CLARITY, SHADOWS & VEGETATION",
                    title: "SSDO Half-Res Mode",
                    configKey: "r_ssdoHalfRes",
                    options: ["0", "1", "2"],
                    baselineValue: "2",
                    currentValue: "0",
                    gpuImpact: .medium,
                    impactNote: "Full-res ambient occlusion",
                    why: "Setting 0 upgrades CryEngine SSDO from quarter/half resolution to full native resolution, removing haloing around foliage.",
                    lineTemplate: "r_ssdoHalfRes = {value}"
                ),
                TuningKnob(
                    id: "kcd.shadowsRes",
                    section: "CLARITY, SHADOWS & VEGETATION",
                    title: "Shadow Map Resolution",
                    configKey: "e_ShadowsMaxTexRes",
                    options: ["1024", "2048", "4096"],
                    baselineValue: "1024",
                    currentValue: "2048",
                    gpuImpact: .medium,
                    impactNote: "Crisp forest shadows",
                    why: "2048 balances sharp tree shadows against CryEngine's single-threaded CPU draw-call ceiling in dense towns.",
                    lineTemplate: "e_ShadowsMaxTexRes = {value}"
                ),
                TuningKnob(
                    id: "kcd.shadowsPool",
                    section: "CLARITY, SHADOWS & VEGETATION",
                    title: "Shadow Pool Size (KB)",
                    configKey: "e_ShadowsPoolSize",
                    options: ["4096", "8192"],
                    baselineValue: "4096",
                    currentValue: "8192",
                    gpuImpact: .low,
                    impactNote: "Stops torchlight thrashing",
                    why: "Doubles the shadow atlas pool so tavern torches and lantern cascades stay stable at night.",
                    lineTemplate: "e_ShadowsPoolSize = {value}"
                ),
                TuningKnob(
                    id: "kcd.mergedMeshes",
                    section: "CLARITY, SHADOWS & VEGETATION",
                    title: "Merged Meshes Pool (KB)",
                    configKey: "e_MergedMeshesPool",
                    options: ["16384", "32768"],
                    baselineValue: "16384",
                    currentValue: "32768",
                    gpuImpact: .low,
                    impactNote: "Smoother grass & brush",
                    why: "Expands CryEngine's procedural vegetation mesh cache for denser Bohemian meadows without pop-in.",
                    lineTemplate: "e_MergedMeshesPool = {value}"
                ),
                TuningKnob(
                    id: "kcd.motionBlur",
                    section: "CLARITY, SHADOWS & VEGETATION",
                    title: "Motion Blur",
                    configKey: "r_MotionBlur",
                    options: ["0", "1", "2"],
                    baselineValue: "2",
                    currentValue: "0",
                    gpuImpact: .low,
                    impactNote: "Clean OLED combat clarity",
                    why: "Disables CryEngine camera blur so sword feints and parries remain razor-clear on high-Hz OLED panels.",
                    lineTemplate: "r_MotionBlur = {value}"
                ),
            ]
        )

        // MARK: 3. Baldur's Gate 3 (Mac) (graphicSettings.lsx)
        let bg3 = GameTuningProfile(
            id: "bg3-mac",
            title: "Baldur's Gate 3 (Mac)",
            shortTitle: "BG3 (Mac)",
            runtimeKind: .nativeMac,
            configFileName: "graphicSettings.lsx",
            patchFormat: .lsxXML,
            validationSummary: "Native arm64 Metal \u{00B7} LSX schema valid",
            presets: [
                TuningPreset(
                    id: "bg3-native",
                    name: "Native Metal",
                    subtitle: "Crisp native resolution, TAA, EDID HDR, Act 3 fog/shadow guard",
                    overrides: [
                        "bg3.hdrPeak": "\(calibratedPeak)",
                        "bg3.aa": "TAA",
                        "bg3.metalfx": "Off",
                        "bg3.fog": "1",
                        "bg3.shadows": "2",
                    ]
                ),
                TuningPreset(
                    id: "bg3-act3-vrr",
                    name: "Act 3 Smooth VRR",
                    subtitle: "Enables MetalFX Quality + trims fog/shadows in Lower City crowds",
                    overrides: [
                        "bg3.hdrPeak": "\(calibratedPeak)",
                        "bg3.aa": "TAA",
                        "bg3.metalfx": "Quality",
                        "bg3.fog": "1",
                        "bg3.shadows": "1",
                    ]
                ),
            ],
            knobs: [
                TuningKnob(
                    id: "bg3.hdrPeak",
                    section: "DISPLAY & HDR (EDID-CALIBRATED)",
                    title: "HDR Peak Luminance",
                    configKey: "HDRMaxLuminance",
                    options: hdrPeakOptions,
                    baselineValue: "400",
                    currentValue: "\(calibratedPeak)",
                    gpuImpact: .negligible,
                    impactNote: edidPeakDesc,
                    why: "Aligns BG3's native Metal HDR output directly to your display's measured IOKit EDID peak nits.",
                    lineTemplate: "<attribute id=\"HDRMaxLuminance\" type=\"float\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "bg3.metalfx",
                    section: "ANTI-ALIASING & METALFX",
                    title: "MetalFX Upscaling",
                    configKey: "MetalFXMode",
                    options: ["Off", "Quality", "Balanced"],
                    baselineValue: "Quality",
                    currentValue: "Off",
                    gpuImpact: .medium,
                    impactNote: "Native Metal on Max/Ultra",
                    why: "M-series Max/Ultra GPUs render BG3 natively at 3440x1440 cleanly; switch to MetalFX Quality only if chasing 120+ Hz in dense Act 3 crowds.",
                    lineTemplate: "<attribute id=\"MetalFXMode\" type=\"FixedString\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "bg3.aa",
                    section: "ANTI-ALIASING & METALFX",
                    title: "Anti-Aliasing",
                    configKey: "AntiAliasing",
                    options: ["None", "SMAA", "TAA"],
                    baselineValue: "SMAA",
                    currentValue: "TAA",
                    gpuImpact: .low,
                    impactNote: "Eliminates armor shimmer",
                    why: "TAA suppresses fine specular aliasing on plate armor, hair strands, and isometric foliage.",
                    lineTemplate: "<attribute id=\"AntiAliasing\" type=\"FixedString\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "bg3.fog",
                    section: "SHADOWS & VOLUMETRICS",
                    title: "Fog Quality",
                    configKey: "FogQuality",
                    options: ["0", "1", "2"],
                    baselineValue: "2",
                    currentValue: "1",
                    gpuImpact: .heavyCliff,
                    impactNote: "Smooths Act 2 & Act 3",
                    why: "High (1) removes the steep volumetric fog GPU cliff in the Shadow-Cursed Lands with virtually identical atmosphere.",
                    lineTemplate: "<attribute id=\"FogQuality\" type=\"int32\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "bg3.shadows",
                    section: "SHADOWS & VOLUMETRICS",
                    title: "Shadow Quality",
                    configKey: "ShadowQuality",
                    options: ["0", "1", "2"],
                    baselineValue: "2",
                    currentValue: "2",
                    gpuImpact: .medium,
                    impactNote: "Sharp character shadows",
                    why: "High (2) preserves crisp conversation lighting; drop to Medium (1) for extra VRR headroom in Baldur's Gate Lower City.",
                    lineTemplate: "<attribute id=\"ShadowQuality\" type=\"int32\" value=\"{value}\" />"
                ),
            ]
        )

        // MARK: 4. Cyberpunk 2077 (Mac Steam/GOG) (UserSettings.json)
        let cyberpunk = GameTuningProfile(
            id: "cyberpunk-mac",
            title: "Cyberpunk 2077 (Mac)",
            shortTitle: "Cyberpunk 2077",
            runtimeKind: .nativeMac,
            configFileName: "UserSettings.json",
            patchFormat: .cyberpunkJSON,
            validationSummary: "Native arm64 Metal \u{00B7} JSON schema valid",
            presets: [
                TuningPreset(
                    id: "cp-metalfx-quality",
                    name: "MetalFX Quality + HDR",
                    subtitle: "Crisp MetalFX Quality, EDID peak HDR, balanced RT reflections",
                    overrides: [
                        "cp.hdrMax": "\(calibratedPeak)",
                        "cp.hdrPaperWhite": "200",
                        "cp.metalfx": "Quality",
                        "cp.sharpness": "0.50",
                        "cp.crowd": "Medium",
                        "cp.rtReflections": "true",
                    ]
                ),
                TuningPreset(
                    id: "cp-native-raster",
                    name: "High-Hz Raster",
                    subtitle: "Disables RT reflections for silky VRR pacing across Night City",
                    overrides: [
                        "cp.hdrMax": "\(calibratedPeak)",
                        "cp.hdrPaperWhite": "200",
                        "cp.metalfx": "Quality",
                        "cp.sharpness": "0.40",
                        "cp.crowd": "Medium",
                        "cp.rtReflections": "false",
                    ]
                ),
            ],
            knobs: [
                TuningKnob(
                    id: "cp.hdrMax",
                    section: "DISPLAY & HDR (EDID-CALIBRATED)",
                    title: "HDR Max Luminance (nits)",
                    configKey: "MaxLuminance",
                    options: hdrPeakOptions,
                    baselineValue: "400",
                    currentValue: "\(calibratedPeak)",
                    gpuImpact: .negligible,
                    impactNote: edidPeakDesc,
                    why: "Matches REDengine's PQ HDR10 neon highlight ceiling to your display's measured IOKit EDID peak brightness (\(edidPeakDesc)).",
                    guardNote: "Use native Steam/GOG copy; MAS sandboxed copies are read-only.",
                    lineTemplate: "\"MaxLuminance\": {value}"
                ),
                TuningKnob(
                    id: "cp.hdrPaperWhite",
                    section: "DISPLAY & HDR (EDID-CALIBRATED)",
                    title: "HDR UI Paper White (nits)",
                    configKey: "PaperWhite",
                    options: ["150", "200", "250", "300"],
                    baselineValue: "150",
                    currentValue: "200",
                    gpuImpact: .negligible,
                    impactNote: "Balanced HUD on OLED",
                    why: "200 nits keeps Night City HUD text readable without triggering aggressive OLED ABL dimming.",
                    lineTemplate: "\"PaperWhite\": {value}"
                ),
                TuningKnob(
                    id: "cp.metalfx",
                    section: "METALFX & SHARPENING",
                    title: "MetalFX Resolution Scaling",
                    configKey: "MetalFXPreset",
                    options: ["Off", "Quality", "Balanced", "Performance"],
                    baselineValue: "Balanced",
                    currentValue: "Quality",
                    gpuImpact: .medium,
                    impactNote: "Best clarity/FPS curve",
                    why: "MetalFX Quality preserves distant billboards and fine wire geometry while delivering a major frame-rate lift at 3440x1440.",
                    lineTemplate: "\"MetalFXPreset\": \"{value}\""
                ),
                TuningKnob(
                    id: "cp.sharpness",
                    section: "METALFX & SHARPENING",
                    title: "MetalFX Sharpness",
                    configKey: "MetalFXSharpness",
                    options: ["0.25", "0.40", "0.50", "0.70"],
                    baselineValue: "0.70",
                    currentValue: "0.50",
                    gpuImpact: .negligible,
                    impactNote: "Avoids neon ringing",
                    why: "0.50 restores crisp detail after temporal upscaling without over-sharpening wet asphalt and neon edges.",
                    lineTemplate: "\"MetalFXSharpness\": {value}"
                ),
                TuningKnob(
                    id: "cp.crowd",
                    section: "NIGHT CITY SIMULATION & RT",
                    title: "Crowd Density",
                    configKey: "CrowdDensity",
                    options: ["Low", "Medium", "High"],
                    baselineValue: "High",
                    currentValue: "Medium",
                    gpuImpact: .medium,
                    impactNote: "Stabilizes 1% lows",
                    why: "Medium maintains lively sidewalks while preventing CPU/animation stalls during fast driving through Japantown.",
                    lineTemplate: "\"CrowdDensity\": \"{value}\""
                ),
                TuningKnob(
                    id: "cp.rtReflections",
                    section: "NIGHT CITY SIMULATION & RT",
                    title: "Ray-Traced Reflections",
                    configKey: "RayTracedReflections",
                    options: ["false", "true"],
                    baselineValue: "false",
                    currentValue: "true",
                    gpuImpact: .heavyCliff,
                    impactNote: "Hardware RT on M3+/M5",
                    why: "Apple Silicon hardware ray tracing accelerates wet street reflections cleanly when paired with MetalFX Quality.",
                    lineTemplate: "\"RayTracedReflections\": {value}"
                ),
            ]
        )

        // MARK: 5. No Man's Sky (Mac) (TKGRAPHICSSETTINGS.MXML)
        let nms = GameTuningProfile(
            id: "nms-mac",
            title: "No Man's Sky (Mac)",
            shortTitle: "No Man's Sky",
            runtimeKind: .nativeMac,
            configFileName: "TKGRAPHICSSETTINGS.MXML",
            patchFormat: .mxml,
            validationSummary: "Native arm64 Metal \u{00B7} MXML schema valid",
            presets: [
                TuningPreset(
                    id: "nms-ultrawide",
                    name: "Native + Ultrawide",
                    subtitle: "Native Metal / MetalFX Quality, balanced GTAO/Volumetrics, 100° FOV",
                    overrides: [
                        "nms.metalfx": "MetalFX_Quality",
                        "nms.ao": "GTAO_High",
                        "nms.volumetrics": "High",
                        "nms.tessellation": "High",
                        "nms.fov": isUltrawide ? "100.000000" : "90.000000",
                    ]
                ),
                TuningPreset(
                    id: "nms-native-pure",
                    name: "Native TAA Purity",
                    subtitle: "Disables upscaling for maximum planetary sharpness",
                    overrides: [
                        "nms.metalfx": "TAA",
                        "nms.ao": "GTAO_High",
                        "nms.volumetrics": "High",
                        "nms.tessellation": "Ultra",
                        "nms.fov": isUltrawide ? "100.000000" : "90.000000",
                    ]
                ),
            ],
            knobs: [
                TuningKnob(
                    id: "nms.metalfx",
                    section: "ANTI-ALIASING & METALFX",
                    title: "Anti-Aliasing / MetalFX",
                    configKey: "AntiAliasingEx2",
                    options: ["TAA", "MetalFX_Quality", "MetalFX_Balanced"],
                    baselineValue: "MetalFX_Balanced",
                    currentValue: "MetalFX_Quality",
                    gpuImpact: .medium,
                    impactNote: "Crisp starfields & foliage",
                    why: "MetalFX Quality delivers clean alien grass and orbital station lines at high frame rates; switch to TAA for pure native rendering.",
                    lineTemplate: "<Property name=\"AntiAliasingEx2\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "nms.ao",
                    section: "LIGHTING, VOLUMETRICS & TERRAIN",
                    title: "Ambient Occlusion (GTAO)",
                    configKey: "AmbientOcclusion",
                    options: ["Off", "GTAO_Standard", "GTAO_High", "GTAO_Ultra"],
                    baselineValue: "GTAO_Ultra",
                    currentValue: "GTAO_High",
                    gpuImpact: .heavyCliff,
                    impactNote: "Ultra hits ~22% GPU cliff",
                    why: "GTAO High retains deep cave and foliage grounding while cutting Ultra's expensive multi-bounce screen-space ray steps.",
                    lineTemplate: "<Property name=\"AmbientOcclusion\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "nms.volumetrics",
                    section: "LIGHTING, VOLUMETRICS & TERRAIN",
                    title: "Volumetric Effects",
                    configKey: "VolumetricsQuality",
                    options: ["Standard", "Enhanced", "High", "Ultra"],
                    baselineValue: "Ultra",
                    currentValue: "High",
                    gpuImpact: .heavyCliff,
                    impactNote: "Smooths storm clouds",
                    why: "High keeps volumetric clouds and atmospheric storms rich without frame drops during planetary entry.",
                    lineTemplate: "<Property name=\"VolumetricsQuality\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "nms.tessellation",
                    section: "LIGHTING, VOLUMETRICS & TERRAIN",
                    title: "Terrain Tessellation",
                    configKey: "TerrainTessellation",
                    options: ["Standard", "High", "Ultra"],
                    baselineValue: "Standard",
                    currentValue: "High",
                    gpuImpact: .low,
                    impactNote: "Sculpted ground detail",
                    why: "High adds crisp 3D depth to planetary rock strata and space station floors with modest Apple GPU cost.",
                    lineTemplate: "<Property name=\"TerrainTessellation\" value=\"{value}\" />"
                ),
                TuningKnob(
                    id: "nms.fov",
                    section: "CAMERA & ULTRAWIDE",
                    title: "On-Foot Field of View",
                    configKey: "FoVOnFoot",
                    options: ["75.000000", "90.000000", "100.000000", "110.000000"],
                    baselineValue: "75.000000",
                    currentValue: isUltrawide ? "100.000000" : "90.000000",
                    gpuImpact: .negligible,
                    impactNote: isUltrawide ? "21:9 ultrawide calibrated" : "16:9 calibrated",
                    why: "Default 75° feels cramped on 21:9 ultrawide panels; 100° gives natural peripheral sightlines without fisheye distortion.",
                    guardNote: "Clamped strictly within Hello Games safe FoV range (60..130).",
                    lineTemplate: "<Property name=\"FoVOnFoot\" value=\"{value}\" />"
                ),
            ]
        )

        return [rdr2, kcd1, bg3, cyberpunk, nms]
    }
}
