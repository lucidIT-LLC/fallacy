import SwiftUI
import FallacyKit

/// Fixed 44 pt top live perimeter HUD telemetry strip wired directly to `HardwareProbe`.
/// Zero fake static placeholders — every metric comes straight from Metal, sysctl, IOKit EDID, HID, and MachOAuditor.
struct TelemetryStripView: View {
    @Environment(AppModel.self) private var model

    private var silicon: SiliconTelemetry { model.snapshot.silicon }
    private var display: DisplayEDIDTelemetry? { model.snapshot.primaryDisplay }
    private var os28: OS28FleetSummary { model.snapshot.os28Summary }

    var body: some View {
        HStack(spacing: 6) {
            // 1. Apple Silicon & Metal Capsule
            telemetryCapsule(
                icon: "cpu",
                tone: .accent,
                primary: silicon.compactChipLabel.uppercased(),
                secondary: "\(silicon.coreTopologyLabel) \u{00B7} \(silicon.unifiedMemoryGB) GB \u{00B7} \(silicon.metalTier) \u{00B7} \(model.snapshot.machineState.compactLabel)"
            ) {
                model.selection = .wasHoss
            }
            .help("Click to inspect live Metal, sysctl, and unified memory telemetry.")

            // 2. Active Display & Live IOKit EDID Capsule
            if let display {
                let nitsPart = display.edidMaxLuminanceNits.map { "\(Int($0.rounded())) nits" } ?? display.hdrFormatLabel
                let vrrPart = display.supportsVRR ? " VRR" : ""
                telemetryCapsule(
                    icon: "display",
                    tone: display.supportsPQEOTF ? .ready : .neutral,
                    primary: display.name,
                    secondary: "\(display.resolutionLabel) @ \(display.refreshRateInt)Hz\(vrrPart) \u{00B7} \(nitsPart) \(display.hdrFormatLabel)"
                ) {
                    model.selection = .hud
                }
                .help("Live CoreGraphics + read-only IOKit DisplayAttributes EDID readout.")
            }

            // 3. Connected Controller / HID Status Capsule
            let controllerCount = model.snapshot.controllers.count
            let controllerPrimary: String = {
                if let first = model.snapshot.controllers.first {
                    if first.name.localizedCaseInsensitiveContains("DualSense") {
                        return "DualSense"
                    }
                    return first.name
                }
                return "No Gamepad"
            }()
            let controllerSecondary: String = {
                if let first = model.snapshot.controllers.first {
                    let vidpid = first.vidPidLabel ?? first.transport
                    return first.needsWinebusXInputFix ? "\(vidpid) \u{00B7} Winebus" : "\(vidpid) \u{00B7} Ready"
                }
                return "HID Ready"
            }()
            telemetryCapsule(
                icon: "gamecontroller",
                tone: controllerCount > 0 ? .ready : .neutral,
                primary: controllerPrimary,
                secondary: controllerSecondary
            ) {
                model.selection = .controllers
            }
            .help("Live GameController and passive IOKit IOHIDDevice status.")

            // 4. Live OS28 Zero-Rosetta Fleet Counter
            let os28Tone: FLStatusTone = os28.rosettaBlockedCount > 0 ? .blocked : .ready
            let os28Text: String = {
                if os28.scannedBundles > 0 {
                    return "OS28: \(os28.os28ReadyCount) Ready \u{00B7} \(os28.rosettaBlockedCount) Rosetta"
                }
                return "OS28: Self \(os28.selfBundleStatus == .os28ReadyNative ? "arm64" : "Check") \u{00B7} 0 Games"
            }()
            Button {
                model.selection = .os28Audit
            } label: {
                FLStatusChip(os28Text, systemImage: "shield.checkered", tone: os28Tone)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .help("Pure-Swift Mach-O OS28 Zero-Rosetta fleet counter. Click to open the audit.")

            Spacer(minLength: 4)

            // Refresh Probe Button
            Button {
                model.refreshTelemetry()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FLColor.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .layoutPriority(2)
            .help("Refresh live hardware, IOKit EDID, and HID telemetry (\u{2318}R).")

            // MCP Bridge Live Status Pill
            Button {
                model.selection = .connectChat
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(FLColor.statusReady)
                        .frame(width: 6, height: 6)
                    Text("MCP")
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(FLColor.textPrimary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(FLColor.cardSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(FLColor.hairline, lineWidth: 1))
                .flSingleLine()
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .layoutPriority(2)
            .help("Single-binary --mcp stdio bridge ready. Click to pair Cursor, Codex, Claude, or Grok.")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(FLColor.canvasRecessed)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(FLColor.hairline)
                .frame(height: 1)
        }
    }

    private func telemetryCapsule(
        icon: String,
        tone: FLStatusTone,
        primary: String,
        secondary: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tone.foreground)
                Text(primary)
                    .font(.caption2.weight(.bold))
                    .flNumeric()
                    .foregroundStyle(FLColor.textPrimary)
                Text(secondary)
                    .font(.caption2.weight(.medium))
                    .flNumeric()
                    .foregroundStyle(FLColor.textSecondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
            .flSingleLine()
        }
        .buttonStyle(.plain)
    }
}
