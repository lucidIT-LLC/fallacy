import SwiftUI
import AppKit
import FallacyKit

/// `Was & HOSS` (⌘6): In-app Was descriptions via on-device Apple Intelligence,
/// HOSS Diagnostic Packet export, and live raw rig telemetry.
struct WasAndHossView: View {
    @Environment(AppModel.self) private var model
    @State private var showTelemetryJSON = false
    @State private var copiedJSON = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Was Local Triage & HOSS Handoff")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(FLColor.textPrimary)
                            FLStatusChip(model.appleIntelligenceStatus.chipLabel, systemImage: "sparkles", tone: model.isAppleIntelligenceAvailable ? .ready : .accent)
                        }
                        Text("On-device Apple Intelligence descriptions, plus a read-only HOSS diagnostic packet export.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    Spacer()
                    Button {
                        model.exportHossDiagnosticPacket()
                    } label: {
                        Label("Export HOSS Packet\u{2026}", systemImage: "square.and.arrow.up")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(FLColor.accentOn)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                // 2-Column Top Grid: Apple Intelligence & Out-of-MAS Power CLI Boundary
                HStack(alignment: .top, spacing: 14) {
                    appleIntelligenceCard
                    powerCLIBoundaryCard
                }

                // Profile Graduation Spec + Raw Telemetry Disclosure
                HStack(alignment: .top, spacing: 14) {
                    graduationSpecCard
                    rawTelemetryCard
                }
            }
            .padding(20)
        }
        .background(FLColor.canvas)
    }

    private var appleIntelligenceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("APPLE INTELLIGENCE", systemImage: "sparkles")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(FLColor.accentText)
                Spacer()
                FLStatusChip(
                    model.appleIntelligenceStatus.chipLabel,
                    systemImage: "cpu.fill",
                    tone: model.isAppleIntelligenceAvailable ? .ready : .neutral
                )
            }

            Text("Was uses Apple Intelligence on this Mac for generated descriptions. Tuning, audits, and rollback stay available either way.")
                .font(.caption)
                .foregroundStyle(FLColor.textSecondary)

            Button {
                model.handleAppleIntelligenceButton()
            } label: {
                Label("Apple Intelligence", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(model.isAppleIntelligenceAvailable ? FLColor.accentOn : FLColor.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        model.isAppleIntelligenceAvailable ? FLColor.accentFill : FLColor.cardElevated,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!model.isAppleIntelligenceAvailable)
            .help(model.isAppleIntelligenceAvailable ? "Open Was descriptions" : "Apple Intelligence is off")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private var powerCLIBoundaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("DEEP FIX BOUNDARY", systemImage: "shippingbox.and.arrow.backward")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(FLColor.accentText)
                Spacer()
                FLStatusChip("Config patches only", tone: .ready)
            }

            Text("Fallacy writes game configs and Wine registry keys, with SHA-256 rollback. Bundle surgery, dyld interposers, and Wine runtime migration stay outside this app. Export a read-only HOSS packet when a later CLI is available.")
                .font(.caption)
                .foregroundStyle(FLColor.textSecondary)

            VStack(spacing: 6) {
                ForEach(PowerCLIBoundarySpec.rules) { rule in
                    let isMAS = rule.owner.hasPrefix("Fallacy.app")
                    HStack(alignment: .top, spacing: 8) {
                        FLStatusChip(isMAS ? "Fallacy.app" : "later CLI", tone: isMAS ? .ready : .warn)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.capability)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FLColor.textPrimary)
                            Text(rule.reason)
                                .font(.caption2)
                                .foregroundStyle(FLColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .flWell(cornerRadius: 8)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private var graduationSpecCard: some View {
        let activeID = model.selectedProfile?.id ?? "rdr2"
        let spec = ProfileGraduationSpec.defaultSpec(for: activeID)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("WAS HOSS PROFILE GRADUATION SPEC", systemImage: "graduationcap.fill")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(FLColor.textSecondary)
                Spacer()
                Text("skills/fallacy-was-triage/SKILL.md")
                    .font(.caption2.monospaced())
                    .foregroundStyle(FLColor.accentText)
            }

            Text("Target catalog path: `\(spec.targetCatalogPath)`")
                .font(.caption.monospaced())
                .foregroundStyle(FLColor.textPrimary)

            ForEach(spec.requiredArtifacts, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(FLColor.statusReady)
                    Text(item)
                        .font(.caption)
                        .foregroundStyle(FLColor.textSecondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }

    private var rawTelemetryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("LIVE HARDWARE SNAPSHOT JSON", systemImage: "waveform.path.ecg")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(FLColor.textSecondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.rawTelemetryJSON(), forType: .string)
                    copiedJSON = true
                } label: {
                    Label(copiedJSON ? "Copied" : "Copy JSON", systemImage: copiedJSON ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(FLColor.accentText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(FLColor.accentTint, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                Text(model.rawTelemetryJSON())
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(FLColor.textPrimary.opacity(0.9))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 146)
            .padding(8)
            .flWell(cornerRadius: 9)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 14)
    }
}
