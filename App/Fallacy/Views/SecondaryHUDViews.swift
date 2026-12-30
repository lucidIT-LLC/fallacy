import SwiftUI
import AppKit
import FallacyKit

// MARK: - OS28 Audit (⌘3)

struct OS28AuditView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("OS28 Zero-Rosetta Audit")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(FLColor.textPrimary)
                        Text("Pure-Swift Mach-O header parser (MH_MAGIC_64 / FAT) scanning default and extra library folders.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    Spacer()
                    Button {
                        model.addLibraryFolder()
                    } label: {
                        Label("Add Library Folder\u{2026}", systemImage: "folder.badge.plus")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(FLColor.accentOn)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                // Self-Audit Card
                auditRowCard(model.selfAuditReport, badgeOverride: "Host Binary Self-Check")

                VStack(alignment: .leading, spacing: 8) {
                    Text("LIBRARY FOLDERS")
                        .font(.caption.weight(.bold))
                        .tracking(0.9)
                        .foregroundStyle(FLColor.textSecondary)

                    Text("Fallacy scans common Steam, GOG, CrossOver, Larian, CD Projekt, Hello Games, and Applications folders automatically.")
                        .font(.callout)
                        .foregroundStyle(FLColor.textSecondary)

                    ForEach(model.bookmarks.libraryRootPaths, id: \.self) { path in
                        HStack {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(FLColor.accentFill)
                            Text(path)
                                .font(.caption.monospaced())
                                .foregroundStyle(FLColor.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            if model.bookmarks.extraRootPaths.contains(path) {
                                Button("Remove") { model.removeExtraLibraryFolder(path: path) }
                                    .buttonStyle(.plain)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FLColor.statusBlocked)
                            } else {
                                Text("Default")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FLColor.textMuted)
                            }
                        }
                        .padding(10)
                        .flCard(cornerRadius: 10)
                    }
                }

                if !model.auditReports.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AUDITED BUNDLES (\(model.auditReports.count))")
                            .font(.caption.weight(.bold))
                            .tracking(0.9)
                            .foregroundStyle(FLColor.textSecondary)
                        ForEach(model.auditReports) { report in
                            auditRowCard(report)
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(FLColor.canvas)
    }

    private func auditRowCard(_ report: AppBundleAuditReport, badgeOverride: String? = nil) -> some View {
        let tone: FLStatusTone = switch report.readiness {
        case .os28ReadyNative, .os28ReadyARM64EC, .os28ReadyStaticRecomp: .ready
        case .rosettaBlocked: .blocked
        case .unknown: .neutral
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.bundleName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(FLColor.textPrimary)
                    Text(report.path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(FLColor.textMuted)
                        .lineLimit(1)
                }
                Spacer()
                if let badgeOverride {
                    FLStatusChip(badgeOverride, tone: .accent)
                }
                FLStatusChip(report.graphicsLayer, tone: .neutral)
                if let sync = report.syncRuntime {
                    FLStatusChip(sync, tone: .accent)
                }
                FLStatusChip(report.readiness.label, systemImage: "shield.checkered", tone: tone)
            }

            HStack(spacing: 14) {
                Text("arm64: \(report.arm64BinaryCount)").flNumeric()
                Text("Universal: \(report.universalBinaryCount)").flNumeric()
                Text("x86_64-only: \(report.x86OnlyBinaryCount)").flNumeric()
                    .foregroundStyle(report.x86OnlyBinaryCount > 0 ? FLColor.statusBlocked : FLColor.textSecondary)
                if report.readOnlyAssetCount > 0 {
                    Text("Read-Only Assets: \(report.readOnlyAssetCount)").flNumeric()
                        .foregroundStyle(FLColor.accentText)
                }
            }
            .font(.caption.monospaced())
            .foregroundStyle(FLColor.textSecondary)

            if !report.advisory.isEmpty {
                Text(report.advisory)
                    .font(.caption)
                    .foregroundStyle(report.readiness == .rosettaBlocked ? FLColor.statusBlocked : FLColor.textSecondary)
            }

            if !report.entries.isEmpty {
                DisclosureGroup("Mach-O Binary Tree (\(report.entries.count) inspected)") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(report.entries.prefix(24)) { entry in
                            HStack(spacing: 8) {
                                Text(entry.sliceKind.rawValue.uppercased())
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(entry.isRosettaBlocker ? FLColor.statusBlocked : FLColor.statusReady)
                                    .frame(width: 72, alignment: .leading)
                                Text(entry.role.rawValue)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(FLColor.textMuted)
                                    .frame(width: 96, alignment: .leading)
                                Text(entry.relativePath)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(FLColor.textPrimary.opacity(0.9))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(8)
                    .flWell(cornerRadius: 8)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(FLColor.accentText)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 12)
    }
}

// MARK: - Controllers (⌘4)

struct ControllersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Controllers & Input Bus")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(FLColor.textPrimary)
                        Text("Live GameController + passive IOKit IOHIDDevice scan (zero Input Monitoring prompts).")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    Spacer()
                    Button("Rescan HID") { model.refreshTelemetry() }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FLColor.accentText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(FLColor.accentTint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if model.snapshot.controllers.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("No Gamepad Attached", systemImage: "gamecontroller")
                            .font(.headline)
                            .foregroundStyle(FLColor.textPrimary)
                        Text("Connect a DualSense (054C:0CE6), DualShock 4, or Xbox Wireless Controller via Bluetooth or USB-C, then click Rescan HID.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .flCard(cornerRadius: 12)
                } else {
                    ForEach(model.snapshot.controllers) { ctrl in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ctrl.name)
                                    .font(.headline)
                                    .foregroundStyle(FLColor.textPrimary)
                                Text("VID:PID \(ctrl.vidPidLabel ?? "N/A") \u{00B7} \(ctrl.transport) \u{00B7} \(ctrl.source)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(FLColor.textSecondary)
                            }
                            Spacer()
                            FLStatusChip(
                                ctrl.needsWinebusXInputFix ? "Needs winebus XInput triad" : "Native Input OK",
                                tone: ctrl.needsWinebusXInputFix ? .warn : .ready
                            )
                        }
                        .padding(14)
                        .flCard(cornerRadius: 12)
                    }
                }

                // Universal Packs for Discovered Bottles / Prefixes
                let bottles = model.discoveredGames.filter { $0.registryPath != nil || $0.bottleConfPath != nil }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("UNIVERSAL BOTTLE & INPUT PACKS")
                            .font(.caption.weight(.bold))
                            .tracking(0.8)
                            .foregroundStyle(FLColor.accentText)
                        Spacer()
                        if bottles.isEmpty {
                            Button("Add Library Folder\u{2026}") { model.addLibraryFolder() }
                                .buttonStyle(.plain)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FLColor.accentText)
                        }
                    }

                    Text("DualSense XInput triad writes Enable SDL=1, Map Controllers=1, and DisableHidraw=1 under Services\\winebus in system.reg. CrossOver Hygiene enforces WINEMSYNC=1 and clears diagnostic HUD overlays (auto-skipped on Hadron inproc_sync prefixes).")
                        .font(.callout)
                        .foregroundStyle(FLColor.textSecondary)

                    if bottles.isEmpty {
                        Text("No CrossOver bottles or standalone Wine prefixes were found in the default or extra library folders.")
                            .font(.caption)
                            .foregroundStyle(FLColor.textMuted)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .flWell(cornerRadius: 8)
                    } else {
                        ForEach(bottles) { game in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(game.title)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(FLColor.textPrimary)
                                        Text(game.rootPath)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(FLColor.textMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    FLStatusChip(game.sourceKind.rawValue, tone: .neutral)
                                    if game.isHadronInprocSync {
                                        FLStatusChip("Hadron inproc_sync", tone: .ready)
                                    }
                                }
                                HStack(spacing: 8) {
                                    if game.registryPath != nil {
                                        Button {
                                            model.applyDualSensePack(for: game)
                                        } label: {
                                            Label("Apply DualSense XInput Triad", systemImage: "gamecontroller.fill")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(FLColor.accentOn)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    if game.bottleConfPath != nil {
                                        Button {
                                            model.applyCrossOverHygienePack(for: game)
                                        } label: {
                                            Label(
                                                game.isHadronInprocSync ? "Hadron Sync (Skipped)" : "Apply WINEMSYNC & HUD Hygiene",
                                                systemImage: "wrench.and.screwdriver"
                                            )
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(FLColor.textPrimary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(game.isHadronInprocSync)
                                    }
                                }
                            }
                            .padding(12)
                            .flWell(cornerRadius: 10)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .flCard(cornerRadius: 12)
            }
            .padding(20)
        }
        .background(FLColor.canvas)
    }
}

// MARK: - Snapshots (⌘5)

struct SnapshotsView: View {
    @Environment(AppModel.self) private var model

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .medium
        return df
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SHA-256 Rollback Vault")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(FLColor.textPrimary)
                        Text("Every profile or bottle write captures an atomic SHA-256 container snapshot before modifying any file.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    Spacer()
                    FLStatusChip("\(model.snapshots.count) Snapshot\(model.snapshots.count == 1 ? "" : "s")", systemImage: "clock.arrow.circlepath", tone: model.snapshots.isEmpty ? .neutral : .ready)
                }

                if model.snapshots.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        FLStatusChip("Zero Live Writes", systemImage: "lock.shield", tone: .ready)
                        Text("No game files have been modified by Fallacy yet. Snapshots appear here automatically before any Apply action, with one-click byte-for-byte SHA-256 verification on restore.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .flCard(cornerRadius: 12)
                } else {
                    ForEach(model.snapshots) { snap in
                        snapshotCard(snap)
                    }
                }
            }
            .padding(20)
        }
        .background(FLColor.canvas)
    }

    private func snapshotCard(_ snap: BackupSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.gameTitle)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(FLColor.textPrimary)
                    Text("\(Self.dateFormatter.string(from: snap.createdAt)) \u{00B7} \(snap.reason)")
                        .font(.caption)
                        .foregroundStyle(FLColor.textSecondary)
                }
                Spacer()
                Button {
                    model.rollbackSnapshot(snap)
                } label: {
                    Label("Rollback & Verify SHA-256", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FLColor.accentOn)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            DisclosureGroup("Manifest (\(snap.files.count) file\(snap.files.count == 1 ? "" : "s"))") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(snap.files) { entry in
                        manifestRow(entry)
                    }
                }
                .padding(8)
                .flWell(cornerRadius: 8)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(FLColor.accentText)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flCard(cornerRadius: 12)
    }

    private func manifestRow(_ entry: BackupFileRecord) -> some View {
        HStack {
            Text(entry.existedBeforePatch ? "RESTORE" : "DELETE NEW")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(entry.existedBeforePatch ? FLColor.statusReady : FLColor.statusWarn)
                .frame(width: 74, alignment: .leading)
            Text(entry.originalPath)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(FLColor.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if let sha = entry.sha256 {
                Text(String(sha.prefix(12)))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(FLColor.textMuted)
            }
        }
    }
}

// MARK: - Collapsible Was Local Triage / MCP Console Drawer (⌘J)

struct WasConsoleDrawerView: View {
    @Environment(AppModel.self) private var model

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private var activeBackendLabel: String {
        model.isAppleIntelligenceAvailable ? "Local AI: Apple Intelligence Ready" : "Local AI: \(model.appleIntelligenceStatus.chipLabel)"
    }

    var body: some View {
        @Bindable var bindableModel = model
        VStack(spacing: 0) {
            Rectangle()
                .fill(FLColor.hairline)
                .frame(height: 1)

            // Drawer Header Bar
            HStack(spacing: 10) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.showConsoleDrawer.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.showConsoleDrawer ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(FLColor.accentFill)
                        Text("WAS / MCP CONSOLE")
                            .font(.caption2.weight(.bold).monospaced())
                            .tracking(0.8)
                            .foregroundStyle(FLColor.textPrimary)
                        Text("(\u{2318}J)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(FLColor.textMuted)
                    }
                }
                .buttonStyle(.plain)

                if model.showConsoleDrawer {
                    HStack(spacing: 4) {
                        ForEach(AppModel.DrawerTab.allCases, id: \.self) { tab in
                            let selected = model.drawerTab == tab
                            Button(tab.rawValue) {
                                model.drawerTab = tab
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(selected ? FLColor.accentOn : FLColor.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(selected ? FLColor.accentFill : FLColor.cardSurface, in: Capsule())
                        }
                    }
                }

                Text("\u{00B7}")
                    .foregroundStyle(FLColor.textMuted)
                Text(activeBackendLabel)
                    .font(.caption2.monospaced())
                    .foregroundStyle(FLColor.accentText)
                Text("\u{00B7}")
                    .foregroundStyle(FLColor.textMuted)
                Text("MCP: \(MCPServer.tools.count) Tools Ready (--mcp)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(FLColor.statusReady)

                Spacer()

                if let latest = model.consoleEntries.last, !model.showConsoleDrawer {
                    Text("[\(latest.source)] \(latest.message)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(FLColor.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(FLColor.canvasRecessed)

            if model.showConsoleDrawer {
                if model.drawerTab == .wasTriage {
                    wasTriageDrawerBody(draft: $bindableModel.wasInputDraft)
                } else {
                    mcpActivityLogBody
                }
            }
        }
    }

    private func wasTriageDrawerBody(draft: Binding<String>) -> some View {
        VStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.wasMessages) { msg in
                            HStack(alignment: .top, spacing: 8) {
                                Text(wasConversationRoleLabel(msg.role))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(wasConversationRoleForeground(msg.role))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(wasConversationRoleFill(msg.role), in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(msg.text)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(msg.role == .notice ? FLColor.statusWarn : FLColor.textPrimary.opacity(0.95))
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let backend = msg.backend {
                                        Text(backend.rawValue)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(FLColor.textMuted)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(7)
                            .background(wasConversationBubbleFill(msg.role), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .id(msg.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .frame(height: 152)
                .onAppear {
                    if let lastID = model.wasMessages.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
                .onChange(of: model.wasMessages.count) {
                    if let lastID = model.wasMessages.last?.id {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            // Quick Triage Chips + Inline Prompt Bar
            HStack(spacing: 6) {
                ForEach(["Check HDR/EDID", "RDR2 Black Viewport", "KCD VRAM Fix", "HOSS CLI Boundary"], id: \.self) { chip in
                    Button(chip) {
                        Task { await model.sendWasQuestion(chip) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FLColor.accentText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(FLColor.accentTint, in: Capsule())
                    .disabled(!model.isAppleIntelligenceAvailable || model.isWasThinking)
                }

                TextField("Ask Was about EDID nits, CVars, DualSense winebus, or OS28\u{2026}", text: draft)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .disabled(!model.isAppleIntelligenceAvailable)
                    .onSubmit {
                        Task { await model.sendWasQuestion() }
                    }

                Button {
                    Task { await model.sendWasQuestion() }
                } label: {
                    Text(model.isWasThinking ? "Thinking\u{2026}" : "Ask Was")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(FLColor.accentOn)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!model.isAppleIntelligenceAvailable || model.isWasThinking)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
        .background(FLColor.canvasRecessed)
    }

    private func wasConversationRoleLabel(_ role: WasTriageMessage.Role) -> String {
        switch role {
        case .was:
            "WAS"
        case .user:
            "YOU"
        case .notice:
            "ERR"
        }
    }

    private func wasConversationRoleForeground(_ role: WasTriageMessage.Role) -> Color {
        switch role {
        case .was:
            FLColor.accentOn
        case .user:
            FLColor.textPrimary
        case .notice:
            FLColor.statusWarn
        }
    }

    private func wasConversationRoleFill(_ role: WasTriageMessage.Role) -> Color {
        switch role {
        case .was:
            FLColor.accentFill
        case .user:
            FLColor.cardElevated
        case .notice:
            FLColor.statusWarnFill
        }
    }

    private func wasConversationBubbleFill(_ role: WasTriageMessage.Role) -> Color {
        switch role {
        case .was:
            FLColor.cardSurface
        case .user:
            FLColor.canvas
        case .notice:
            FLColor.statusWarnFill
        }
    }

    private var mcpActivityLogBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.consoleEntries) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Self.timeFormatter.string(from: entry.timestamp))
                            .font(.system(size: 11, design: .monospaced))
                            .flNumeric()
                            .foregroundStyle(FLColor.textMuted)
                        Text("[\(entry.source)]")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(entry.tone.foreground)
                            .frame(width: 78, alignment: .leading)
                        Text(entry.message)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(FLColor.textPrimary.opacity(0.9))
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(height: 150)
        .background(FLColor.canvasRecessed)
    }
}

// MARK: - Settings & About

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Fallacy\u{2122} Settings")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(FLColor.textPrimary)
                Spacer()
                FLStatusChip("All features unlocked", systemImage: "checkmark.seal.fill", tone: .ready)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("LIBRARY FOLDERS")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(FLColor.accentText)

                Text("Fallacy is free. Profiles, rollback, DualSense packs, and the local MCP bridge are unlocked.")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(FLColor.textPrimary)

                Text("Default folders are scanned automatically. Add an extra folder only for games stored somewhere else.")
                    .font(.caption)
                    .foregroundStyle(FLColor.textSecondary)

                Button("Add Library Folder\u{2026}") {
                    model.addLibraryFolder()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .flCard(cornerRadius: 12)

            HStack(spacing: 12) {
                Link("Privacy Policy", destination: FallacyLegal.privacyPolicyURL)
                    .font(.caption)
                    .foregroundStyle(FLColor.accentText)
                Link("Support", destination: FallacyLegal.supportURL)
                    .font(.caption)
                    .foregroundStyle(FLColor.accentText)
                Link("Source", destination: FallacyLegal.sourceURL)
                    .font(.caption)
                    .foregroundStyle(FLColor.accentText)
                Spacer()
            }
            Text(FallacyLegal.creditLine)
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
            Text(FallacyLegal.trademarkLine)
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
            Text(FallacyLegal.productTrademarkLine)
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
        }
        .padding(22)
        .frame(width: 520, height: 380)
        .background(FLColor.canvas)
    }
}

struct AboutView: View {
    static let windowID = "about-fallacy"

    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        if let build = info?["CFBundleVersion"] as? String, !build.isEmpty {
            return "Version \(short) (\(build))"
        }
        return "Version \(short)"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image("FallacyGlyph20")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 52, height: 52)
                .foregroundStyle(FLColor.accentFill)
                .padding(16)
                .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
                .padding(.top, 12)

            Text("Fallacy\u{2122} by o-MATIC\u{2122}")
                .font(.title3.weight(.bold))
                .foregroundStyle(FLColor.textPrimary)

            Text("Game Tuner for Apple Silicon")
                .font(.callout)
                .foregroundStyle(FLColor.accentText)

            Text(versionLine)
                .font(.caption.monospaced())
                .foregroundStyle(FLColor.textSecondary)

            Spacer(minLength: 8)

            Text(FallacyLegal.creditLine)
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
            Text(FallacyLegal.trademarkLine)
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
            Text(FallacyLegal.productTrademarkLine)
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
                .multilineTextAlignment(.center)

            Text("\u{00A9} 2026 lucidIT LLC \u{00B7} com.lucidit.Fallacy")
                .font(.caption2)
                .foregroundStyle(FLColor.textMuted)
                .padding(.bottom, 12)
        }
        .padding(24)
        .frame(width: 380, height: 340)
        .background(FLColor.canvas)
    }
}
