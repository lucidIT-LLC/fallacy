import SwiftUI
import FallacyKit

/// `HUD` (⌘1): Live Rig & Display HUD Overview powered by real `HardwareProbe` telemetry.
struct HUDOverviewView: View {
    @Environment(AppModel.self) private var model

    private var silicon: SiliconTelemetry { model.snapshot.silicon }
    private var display: DisplayEDIDTelemetry? { model.snapshot.primaryDisplay }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("FALLACY\u{2122}")
                                .font(.title2.weight(.bold))
                                .tracking(0.6)
                                .foregroundStyle(FLColor.textPrimary)
                            FLStatusChip("LIVE HUD", systemImage: "dot.radiowaves.left.and.right", tone: .accent)
                        }
                        Text("Game Tuner for Apple Silicon \u{00B7} Real-time hardware, EDID HDR & Zero-Rosetta telemetry")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    Spacer()
                    Button {
                        model.selection = .tuner
                    } label: {
                        Label("Open Tuner Workbench", systemImage: "slider.horizontal.3")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(FLColor.accentOn)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                // Primary 2-column Live Hardware + Display EDID Telemetry Grid
                HStack(alignment: .top, spacing: 14) {
                    siliconCard
                    displayEDIDCard
                }

                // Secondary 2-column Controllers + OS28 Readiness Grid
                HStack(alignment: .top, spacing: 14) {
                    controllersCard
                    os28Card
                }

                // Curated V1 Profiles Quick Launch Deck
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("CALIBRATED PROFILES")
                            .font(.caption.weight(.bold))
                            .tracking(1.0)
                            .foregroundStyle(FLColor.textSecondary)
                        Spacer()
                        Text("EDID-derived targets \u{00B7} Zero disk writes until applied")
                            .font(.caption)
                            .foregroundStyle(FLColor.textMuted)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(model.profiles) { profile in
                            Button {
                                model.selectProfile(profile.id)
                                model.selection = .tuner
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(profile.title)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(FLColor.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "arrow.up.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(FLColor.accentFill)
                                    }
                                    HStack(spacing: 6) {
                                        FLStatusChip(profile.runtimeKind.rawValue, tone: .neutral)
                                        FLStatusChip("\(profile.modifiedKnobs.count) diffs", tone: .accent)
                                    }
                                    Text("\(profile.configFileName) \u{00B7} \(profile.validationSummary)")
                                        .font(.caption)
                                        .foregroundStyle(FLColor.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .flCard(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !model.discoveredGames.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("DISCOVERED LOCAL INSTALLS (\(model.discoveredGames.count))")
                                .font(.caption.weight(.bold))
                                .tracking(1.0)
                                .foregroundStyle(FLColor.textSecondary)
                            ForEach(model.discoveredGames) { game in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(game.title)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(FLColor.textPrimary)
                                        Text(game.configPaths.first ?? game.rootPath)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(FLColor.textMuted)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    FLStatusChip(game.sourceKind.rawValue, tone: .neutral)
                                    if !game.isWritable {
                                        FLStatusChip("Read-Only \u{00B7} MAS Container", systemImage: "lock.fill", tone: .warn)
                                    }
                                }
                                .padding(10)
                                .flCard(cornerRadius: 10)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding(20)
        }
        .background(FLColor.canvas)
    }

    private var siliconCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("APPLE SILICON & METAL", systemImage: "cpu")
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
                    .foregroundStyle(FLColor.accentText)
                Spacer()
                FLStatusChip(silicon.metalTier, systemImage: "sparkles", tone: .ready)
            }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(silicon.chipName)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(FLColor.textPrimary)
                    Text("\(silicon.machineModel) \u{00B7} \(silicon.macOSVersion)")
                        .font(.callout.weight(.medium))
                        .flNumeric()
                        .foregroundStyle(FLColor.textSecondary)
                }

            HStack(spacing: 10) {
                metricWell(
                    label: "CPU TOPOLOGY",
                    value: "\(silicon.totalCPUCores) Cores",
                    detail: "\(silicon.perfLevel0Cores) \(silicon.perfLevel0Name) \u{00B7} \(silicon.perfLevel1Cores) \(silicon.perfLevel1Name)"
                )
                metricWell(
                    label: "GPU CORES",
                    value: silicon.gpuCoreCount.map { "\($0) Cores" } ?? "Apple GPU",
                    detail: silicon.supportsMetalFX ? "MetalFX Ready" : "Standard Metal"
                )
                metricWell(
                    label: "UNIFIED RAM",
                    value: "\(silicon.unifiedMemoryGB) GB",
                    detail: String(format: "%.1f GB Metal max", silicon.recommendedVRAMGB)
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private var displayEDIDCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("ACTIVE DISPLAY & IOKIT EDID", systemImage: "display")
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
                    .foregroundStyle(FLColor.accentText)
                Spacer()
                if let display {
                    FLStatusChip(display.hdrFormatLabel, systemImage: "sun.max.fill", tone: display.supportsPQEOTF ? .ready : .neutral)
                }
            }

            if let display {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(display.name)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(FLColor.textPrimary)
                    if let mfg = display.manufacturerID {
                        Text(mfg)
                            .font(.caption.weight(.bold).monospaced())
                            .foregroundStyle(FLColor.textMuted)
                    }
                }

                HStack(spacing: 10) {
                    metricWell(
                        label: "ACTIVE MODE",
                        value: display.resolutionLabel,
                        detail: "\(display.refreshRateInt) Hz \u{00B7} \(display.vrrRangeLabel ?? "Fixed Hz")"
                    )
                    metricWell(
                        label: "EDID PEAK / AVG",
                        value: display.edidMaxLuminanceNits.map { String(format: "%.1f nits", $0) } ?? "N/A",
                        detail: display.edidMaxFrameAverageNits.map { String(format: "Avg %.1f nits", $0) } ?? "No static meta"
                    )
                    metricWell(
                        label: "GAME HDR TARGET",
                        value: display.recommendedGameHDRPeakNits.map { "\($0) nits" } ?? "SDR",
                        detail: display.supportsHDR10Plus ? "HDR10+ OK" : "HDR10+ Off"
                    )
                }
            } else {
                Text("No active display reported by CoreGraphics.")
                    .font(.callout)
                    .foregroundStyle(FLColor.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private var controllersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("CONTROLLERS & INPUT BUS", systemImage: "gamecontroller")
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
                    .foregroundStyle(FLColor.textSecondary)
                Spacer()
                FLStatusChip(
                    model.snapshot.controllers.isEmpty ? "0 Connected" : "\(model.snapshot.controllers.count) Connected",
                    tone: model.snapshot.controllers.isEmpty ? .neutral : .ready
                )
            }

            if model.snapshot.controllers.isEmpty {
                Text("No Bluetooth or USB gamepads currently attached. Pair a DualSense or Xbox Wireless controller to inspect VID:PID and CrossOver winebus XInput status.")
                    .font(.callout)
                    .foregroundStyle(FLColor.textSecondary)
            } else {
                ForEach(model.snapshot.controllers) { ctrl in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ctrl.name)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(FLColor.textPrimary)
                            Text("\(ctrl.vidPidLabel ?? ctrl.transport) \u{00B7} \(ctrl.source)")
                                .font(.caption.monospaced())
                                .foregroundStyle(FLColor.textSecondary)
                        }
                        Spacer()
                        FLStatusChip(
                            ctrl.needsWinebusXInputFix ? "Winebus XInput Advised" : "Ready",
                            tone: ctrl.needsWinebusXInputFix ? .warn : .ready
                        )
                    }
                    .padding(10)
                    .flWell(cornerRadius: 9)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private var os28Card: some View {
        let summary = model.snapshot.os28Summary
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("MACOS 28 ZERO-ROSETTA AUDIT", systemImage: "shield.checkered")
                    .font(.caption.weight(.bold))
                    .tracking(0.9)
                    .foregroundStyle(FLColor.textSecondary)
                Spacer()
                FLStatusChip(
                    summary.rosettaBlockedCount > 0 ? "\(summary.rosettaBlockedCount) Blocked" : "Zero Blockers",
                    systemImage: summary.rosettaBlockedCount > 0 ? "exclamationmark.triangle.fill" : "checkmark",
                    tone: summary.rosettaBlockedCount > 0 ? .blocked : .ready
                )
            }

            HStack(spacing: 10) {
                metricWell(
                    label: "FALLACY.APP",
                    value: model.selfAuditReport.readiness == .os28ReadyNative ? "arm64 Pure" : model.selfAuditReport.readiness.label,
                    detail: "\(model.selfAuditReport.arm64BinaryCount) arm64 \u{00B7} \(model.selfAuditReport.x86OnlyBinaryCount) x86_64"
                )
                metricWell(
                    label: "LIBRARY FOLDERS",
                    value: "\(model.bookmarks.libraryRootPaths.count)",
                    detail: "\(summary.scannedBundles) .app bundle(s) audited"
                )
            }

            HStack {
                Button {
                    model.addLibraryFolder()
                } label: {
                    Label("Add Library Folder\u{2026}", systemImage: "folder.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FLColor.accentText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(FLColor.accentTint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Open Full Audit \u{2192}") {
                    model.selection = .os28Audit
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(FLColor.accentText)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private func metricWell(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(FLColor.textMuted)
            Text(value)
                .font(.headline.weight(.bold))
                .flNumeric()
                .foregroundStyle(FLColor.textPrimary)
                .lineLimit(1)
            Text(detail)
                .font(.caption2)
                .flNumeric()
                .foregroundStyle(FLColor.textSecondary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flWell(cornerRadius: 10)
    }
}
