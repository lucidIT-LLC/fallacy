import SwiftUI
import FallacyKit

/// `Tuner` (⌘2): Tweaker Workbench + Fixed 340 pt "The Why" & Live Diff Column.
struct WorkbenchView: View {
    @Environment(AppModel.self) private var model
    @State private var showForkPopover = false
    @State private var forkNameInput = ""

    var body: some View {
        HStack(spacing: 0) {
            // Left: Primary Tweaker Workbench
            if let profile = model.selectedProfile {
                workbenchColumn(for: profile)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Hairline divider
                Rectangle()
                    .fill(FLColor.hairline)
                    .frame(width: 1)

                // Right: Fixed 340 pt "The Why" & Live Diff Column
                whyAndDiffColumn(for: profile)
                    .frame(width: 340)
                    .frame(maxHeight: .infinity)
                    .background(FLColor.canvasRecessed)
            }
        }
        .background(FLColor.canvas)
    }

    private func workbenchColumn(for profile: GameTuningProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 5-Game Curated V1 Selector Bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(model.profiles) { p in
                            let active = p.id == profile.id
                            Button {
                                model.selectProfile(p.id)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(p.shortTitle)
                                        .font(.caption.weight(active ? .bold : .medium))
                                        .foregroundStyle(active ? FLColor.accentOn : FLColor.textSecondary)
                                        .flSingleLine()
                                    if !p.modifiedKnobs.isEmpty {
                                        Text("\(p.modifiedKnobs.count)")
                                            .font(.system(size: 9, weight: .bold).monospacedDigit())
                                            .foregroundStyle(active ? FLColor.accentOn.opacity(0.9) : FLColor.accentText)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(
                                                active ? Color.black.opacity(0.18) : FLColor.accentTint,
                                                in: Capsule()
                                            )
                                    }
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    active ? FLColor.accentFill : FLColor.cardSurface,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        active ? FLColor.accentFill : FLColor.hairline,
                                        lineWidth: 1
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .help("\(p.title) (\(p.configFileName))")
                        }
                    }
                }

                // Active Game Header Card
                gameHeaderCard(for: profile)

                // Grouped Tweaker Knobs
                ForEach(profile.sections, id: \.self) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section)
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.9)
                            .foregroundStyle(FLColor.textSecondary)
                            .padding(.top, 4)

                        VStack(spacing: 1) {
                            let sectionKnobs = profile.knobs.filter { $0.section == section }
                            ForEach(sectionKnobs) { knob in
                                knobRow(knob)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .flCard(cornerRadius: 12)
                    }
                }
            }
            .padding(18)
        }
    }

    private func gameHeaderCard(for profile: GameTuningProfile) -> some View {
        let matched = model.matchedDiscoveredGame(for: profile.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(FLColor.textPrimary)
                    HStack(spacing: 6) {
                        FLStatusChip(profile.runtimeKind.rawValue, systemImage: "cpu", tone: .accent)
                        FLStatusChip(profile.configFileName, systemImage: "doc.text", tone: .neutral)
                        if let matched {
                            FLStatusChip(
                                matched.isWritable ? "Writable Install Linked" : "Read-Only · MAS Container",
                                systemImage: matched.isWritable ? "checkmark.seal.fill" : "lock.fill",
                                tone: matched.isWritable ? .ready : .warn
                            )
                        } else {
                            FLStatusChip(
                                "Preview Mode \u{00B7} Game Not Found",
                                systemImage: "lock.shield",
                                tone: .warn
                            )
                        }
                    }
                }
                Spacer()

                // Recipe Export / Import
                HStack(spacing: 6) {
                    Button {
                        model.importSelectedProfileRecipe()
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(FLColor.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Import a validated Fallacy JSON tuning recipe")

                    Button {
                        model.exportSelectedProfileRecipe()
                    } label: {
                        Label("Export JSON", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(FLColor.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Export current knob values as a portable JSON recipe")
                }
            }

            // Calibrated Presets + Fork + Reset Strip
            HStack(spacing: 7) {
                Text("PRESETS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(FLColor.textMuted)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(profile.presets) { preset in
                            let selected = model.activePresetName == preset.name
                            Button {
                                model.applyPreset(preset)
                            } label: {
                                HStack(spacing: 5) {
                                    if selected {
                                        Circle()
                                            .fill(FLColor.accentFill)
                                            .frame(width: 6, height: 6)
                                    }
                                    Text(preset.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(selected ? FLColor.textPrimary : FLColor.textSecondary)
                                        .flSingleLine()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? FLColor.accentTint : FLColor.canvasRecessed,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(selected ? FLColor.accentFill.opacity(0.6) : FLColor.hairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .help(preset.subtitle)
                        }
                    }
                }

                Spacer(minLength: 4)

                Button {
                    forkNameInput = ""
                    showForkPopover = true
                } label: {
                    Label("Fork", systemImage: "tuningfork")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FLColor.accentText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(FLColor.accentTint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showForkPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Fork Current Knobs as Preset")
                            .font(.callout.weight(.semibold))
                        TextField("Preset name (e.g. Ultrawide Night)", text: $forkNameInput)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                        HStack {
                            Spacer()
                            Button("Cancel") { showForkPopover = false }
                            Button("Save Fork") {
                                model.forkSelectedProfilePreset(named: forkNameInput)
                                showForkPopover = false
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(14)
                }

                Button {
                    model.resetSelectedProfile()
                } label: {
                    Label("Reset All", systemImage: "arrow.uturn.backward")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FLColor.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .flCard(cornerRadius: 14)
    }

    private func knobRow(_ knob: TuningKnob) -> some View {
        let isFocused = model.focusedKnob?.id == knob.id
        return HStack(spacing: 10) {
            // Focus indicator bar
            RoundedRectangle(cornerRadius: 2)
                .fill(isFocused ? FLColor.accentFill : (knob.isModified ? FLColor.accentFill.opacity(0.35) : .clear))
                .frame(width: 3, height: 30)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(knob.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(FLColor.textPrimary)
                    if knob.guardNote != nil {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundStyle(FLColor.accentText)
                            .help(knob.guardNote ?? "")
                    }
                }
                HStack(spacing: 7) {
                    impactMicroMeter(knob.gpuImpact)
                    impactPill(knob.gpuImpact)
                    Text(knob.impactNote)
                        .font(.caption)
                        .flNumeric()
                        .foregroundStyle(FLColor.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // Single-knob reset button when modified
            if knob.isModified {
                Button {
                    model.resetSingleKnob(knob.id)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(FLColor.textSecondary)
                        .frame(width: 24, height: 24)
                        .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Reset \(knob.title) to baseline (\(knob.baselineValue))")
            }

            // Interactive value selector
            Menu {
                ForEach(knob.options, id: \.self) { option in
                    Button {
                        model.setKnobValue(option, for: knob.id)
                    } label: {
                        HStack {
                            Text(option)
                            if option == knob.currentValue {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(knob.currentValue)
                        .font(.caption.weight(.bold).monospaced())
                        .flNumeric()
                        .foregroundStyle(knob.isModified ? FLColor.accentFill : FLColor.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(FLColor.textMuted)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minWidth: 122, alignment: .trailing)
                .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(knob.isModified ? FLColor.accentFill.opacity(0.45) : FLColor.hairline, lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isFocused ? FLColor.cardElevated : FLColor.cardSurface)
        .contentShape(Rectangle())
        .onTapGesture {
            model.focusedKnobID = knob.id
        }
    }

    private func impactMicroMeter(_ impact: GPUImpactLevel) -> some View {
        let tone: FLStatusTone = switch impact {
        case .negligible: .ready
        case .low: .accent
        case .medium: .warn
        case .heavyCliff: .blocked
        }
        return HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { level in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(level <= impact.meterBars ? tone.foreground : FLColor.hairline)
                    .frame(width: 4, height: CGFloat(5 + level * 2))
            }
        }
        .frame(height: 13, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func impactPill(_ impact: GPUImpactLevel) -> some View {
        let tone: FLStatusTone = switch impact {
        case .negligible: .ready
        case .low: .accent
        case .medium: .warn
        case .heavyCliff: .blocked
        }
        return Text(impact.rawValue.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tone.background, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .flSingleLine()
    }

    private func whyAndDiffColumn(for profile: GameTuningProfile) -> some View {
        let validation = model.selectedProfileValidation
        let matched = model.matchedDiscoveredGame(for: profile.id)
        return VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                Text("THE WHY & LIVE DIFF")
                    .font(.caption.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(FLColor.accentText)
                Spacer()
                FLStatusChip("\(profile.modifiedKnobs.count) staged", tone: profile.modifiedKnobs.isEmpty ? .neutral : .accent)
            }

            // Focused Knob Rationale Card
            if let knob = model.focusedKnob {
                VStack(alignment: .leading, spacing: 8) {
                    Text("FOCUSED KNOB")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(FLColor.textMuted)

                    Text(knob.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(FLColor.textPrimary)

                    HStack(spacing: 6) {
                        Text(knob.configKey)
                            .font(.caption2.monospaced())
                            .foregroundStyle(FLColor.textSecondary)
                        Text("\u{2192}")
                            .font(.caption2)
                            .foregroundStyle(FLColor.textMuted)
                        Text(knob.currentValue)
                            .font(.caption2.weight(.bold).monospaced())
                            .foregroundStyle(FLColor.accentFill)
                    }

                    Text(knob.why)
                        .font(.callout)
                        .foregroundStyle(FLColor.textPrimary.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)

                    if let guardNote = knob.guardNote {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.caption)
                                .foregroundStyle(FLColor.statusWarn)
                            Text(guardNote)
                                .font(.caption)
                                .foregroundStyle(FLColor.statusWarn)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FLColor.statusWarnFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(13)
                .flCard(cornerRadius: 12)
            }

            // Pending Live Unified Diff Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("PENDING DIFF (\(profile.configFileName))")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(FLColor.textMuted)
                    Spacer()
                    Text(profile.configFormat)
                        .font(.caption2.monospaced())
                        .foregroundStyle(FLColor.textMuted)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        if profile.pendingDiffLines.isEmpty {
                            Text("No staged changes. Adjust a knob or choose a calibrated preset.")
                                .font(.caption)
                                .foregroundStyle(FLColor.textSecondary)
                                .padding(8)
                        } else {
                            ForEach(profile.pendingDiffLines) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(line.kind == .removed ? "-" : "+")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(line.kind == .removed ? FLColor.statusBlocked : FLColor.statusReady)
                                    Text(line.text)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(line.kind == .removed ? FLColor.statusBlocked : FLColor.statusReady)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .textSelection(.enabled)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    line.kind == .removed ? FLColor.statusBlockedFill.opacity(0.65) : FLColor.statusReadyFill.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                                )
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(6)
                .background(FLColor.canvas, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))

                HStack(spacing: 6) {
                    let isOK = validation?.isValid ?? true
                    Image(systemName: isOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(isOK ? FLColor.statusReady : FLColor.statusBlocked)
                    Text(isOK ? profile.validationSummary : (validation?.errors.first?.message ?? "Guardrail error"))
                        .font(.caption2)
                        .foregroundStyle(isOK ? FLColor.textSecondary : FLColor.statusBlocked)
                        .lineLimit(2)
                }
            }
            .padding(13)
            .frame(maxHeight: .infinity)
            .flCard(cornerRadius: 12)

            // Action Footer
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        let report = ProfileValidator.validate(profile, unifiedMemoryGB: model.snapshot.silicon.unifiedMemoryGB)
                        model.log(
                            source: "GUARD",
                            message: report.isValid
                                ? "Validated \(profile.modifiedKnobs.count) staged knob(s) for \(profile.configFileName) (\(report.warnings.count) warning(s))."
                                : "Guardrail blocked: \(report.errors.map(\.message).joined(separator: "; "))",
                            tone: report.isValid ? .ready : .blocked
                        )
                        model.showConsoleDrawer = true
                    } label: {
                        Text("Dry-Run Validate")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FLColor.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        model.applySelectedProfileOrGrant()
                    } label: {
                        Text(matched?.isWritable == true ? "Backup & Apply" : "Find Game Folder\u{2026}")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(FLColor.accentOn)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!(validation?.isValid ?? true))
                }
                Text("Writes stay disabled until a folder is granted and an atomic SHA-256 BackupStore snapshot succeeds.")
                    .font(.caption2)
                    .foregroundStyle(FLColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
    }
}
