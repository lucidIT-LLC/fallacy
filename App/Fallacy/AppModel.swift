import Foundation
import AppKit
import Observation
import FallacyKit

enum HUDDestination: String, CaseIterable, Identifiable, Hashable {
    case hud
    case tuner
    case os28Audit
    case controllers
    case snapshots
    case wasHoss
    case connectChat
    case chatTune

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hud: "Fleet"
        case .tuner: "Workbench"
        case .os28Audit: "OS28 Audit"
        case .controllers: "Input & Bottles"
        case .snapshots: "Snapshots"
        case .wasHoss: "Was & HOSS"
        case .connectChat: "Connect Chat"
        case .chatTune: "Tune Chat"
        }
    }

    var purpose: String {
        switch self {
        case .hud: "Live Apple Silicon, display EDID luminance, and discovered fleet overview."
        case .tuner: "Tweaker Workbench with 5 curated V1 profiles, guardrails, and live diffs."
        case .os28Audit: "Pure-Swift Mach-O header scanner for macOS 28 Zero-Rosetta verification."
        case .controllers: "Paired GameController & passive HID inspection with DualSense winebus & bottle hygiene."
        case .snapshots: "Atomic SHA-256 backup vault and single-click config rollback history."
        case .wasHoss: "Was on-device Apple Intelligence descriptions, HOSS packet export & fallacy-cli boundary."
        case .connectChat: "Connect Claude, Claude Code, Codex, Cursor, or Grok to Fallacy’s local --mcp bridge."
        case .chatTune: "Ask Apple Intelligence to propose settings changes for any installed game, then approve before writing."
        }
    }

    var systemImage: String {
        switch self {
        case .hud: "square.grid.2x2"
        case .tuner: "slider.horizontal.3"
        case .os28Audit: "shield.checkered"
        case .controllers: "gamecontroller"
        case .snapshots: "clock.arrow.circlepath"
        case .wasHoss: "terminal"
        case .connectChat: "link"
        case .chatTune: "bubble.left.and.bubble.right"
        }
    }

    var shortcutDigit: Character {
        switch self {
        case .hud: "1"
        case .tuner: "2"
        case .os28Audit: "3"
        case .controllers: "4"
        case .snapshots: "5"
        case .wasHoss: "6"
        case .connectChat: "7"
        case .chatTune: "8"
        }
    }

    var shortcutLabel: String { "\u{2318}\(shortcutDigit)" }
}

struct ConsoleEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let source: String
    let message: String
    let tone: FLStatusTone
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    let bookmarks = LibraryRootStore()
    let backupStore = BackupStore()
    let wasTriageEngine = WasTriageEngine()
    let chatTuningEngine = ChatTuningEngine()

    var selection: HUDDestination = .hud
    var hoveredDestination: HUDDestination?
    var showConsoleDrawer: Bool = false
    var drawerTab: DrawerTab = .wasTriage

    enum DrawerTab: String, CaseIterable {
        case wasTriage = "Was Local Triage"
        case mcpLog = "MCP & Activity Log"
    }

    var snapshot: HardwareSnapshot
    var profiles: [GameTuningProfile] = []
    var selectedProfileID: String = "rdr2"
    var focusedKnobID: String? = "rdr2.af"
    var activePresetName: String = "Native Purity"

    var auditReports: [AppBundleAuditReport] = []
    var discoveredGames: [DiscoveredGame] = []
    var snapshots: [BackupSnapshot] = []
    var selfAuditReport: AppBundleAuditReport
    var consoleEntries: [ConsoleEntry] = []
    var lastStatusBanner: String?

    // Was Local Triage — Apple Intelligence only
    var wasMessages: [WasTriageMessage] = []
    var wasInputDraft: String = ""
    var isWasThinking: Bool = false
    var appleIntelligenceStatus: WasAppleIntelligenceStatus = WasOnDeviceModel.status

    var isAppleIntelligenceAvailable: Bool {
        appleIntelligenceStatus.isAvailable
    }

    private var appleIntelligenceMonitorTask: Task<Void, Never>?
    private var appleIntelligencePreparingTask: Task<Void, Never>?
    private var libraryScanTask: Task<Void, Never>?
    private var libraryScanGeneration = 0
    var isLibraryScanInFlight = false

    let isSmokeTestMode: Bool
    let isDemoScreenshotMode: Bool

    init() {
        let args = ProcessInfo.processInfo.arguments
        self.isSmokeTestMode = args.contains("--smoke-test")
        self.isDemoScreenshotMode = args.contains("--demo-screenshots")

        let initialSnapshot: HardwareSnapshot = self.isDemoScreenshotMode
            ? DemoFixtures.hardwareSnapshot()
            : HardwareProbe.capture(bookmarks: bookmarks, includeBookmarkedOS28Audit: false)
        self.snapshot = initialSnapshot
        self.selfAuditReport = MachOAuditor.auditAppBundle(at: Bundle.main.bundleURL)
        self.profiles = WorkbenchCatalog.profiles(for: initialSnapshot)
        self.selectedProfileID = self.profiles.first?.id ?? "rdr2"
        self.focusedKnobID = self.profiles.first?.knobs.first(where: { $0.id == "rdr2.af" })?.id ?? self.profiles.first?.knobs.first?.id
        self.wasMessages = []

        if let screenArg = args.first(where: { $0.hasPrefix("--demo-screen=") }) {
            let raw = String(screenArg.dropFirst("--demo-screen=".count)).lowercased()
            switch raw {
            case "tuner", "workbench": self.selection = .tuner
            case "audit", "os28": self.selection = .os28Audit
            case "controllers": self.selection = .controllers
            case "snapshots": self.selection = .snapshots
            case "was", "hoss":
                self.selection = .wasHoss
                self.showConsoleDrawer = true
                self.drawerTab = .wasTriage
            case "connect", "mcp":
                self.selection = .connectChat
            case "chat", "tune-chat", "chattune":
                self.selection = .chatTune
            default: self.selection = .hud
            }
        } else if isDemoScreenshotMode {
            self.selection = .hud
        } else if isSmokeTestMode {
            self.selection = .tuner
        }

        if isSmokeTestMode || isDemoScreenshotMode {
            self.showConsoleDrawer = true
        }

        log(
            source: "PROBE",
            message: "\(initialSnapshot.silicon.compactChipLabel) (\(initialSnapshot.silicon.coreTopologyLabel), \(initialSnapshot.silicon.unifiedMemoryGB) GB, \(initialSnapshot.silicon.metalTier)) online.",
            tone: .ready
        )
        if let display = initialSnapshot.primaryDisplay {
            let edidNote = display.edidMaxLuminanceNits.map { String(format: "%.1f nits peak", $0) } ?? "EDR"
            log(
                source: "EDID",
                message: "\(display.name) \(display.resolutionLabel) @ \(display.refreshRateInt) Hz · \(display.hdrFormatLabel) (\(edidNote)).",
                tone: .accent
            )
        }
        log(
            source: "MCP",
            message: "Single-binary stdio bridge ready (`--mcp`: typed tools, zero shell).",
            tone: .ready
        )

        if isDemoScreenshotMode {
            refreshBookmarkedAudits()
        } else {
            snapshots = backupStore.listSnapshots()
        }
    }

    func start() {
        refreshTelemetry()
        refreshBookmarkedAudits()
        startAppleIntelligenceAvailabilityMonitoring()
    }

    func refreshAppleIntelligenceAvailability() {
        appleIntelligenceStatus = WasOnDeviceModel.status
        updateAppleIntelligencePreparingPoll()
    }

    var selectedProfileIndex: Int? {
        profiles.firstIndex(where: { $0.id == selectedProfileID })
    }

    var selectedProfile: GameTuningProfile? {
        guard let idx = selectedProfileIndex else { return nil }
        return profiles[idx]
    }

    var focusedKnob: TuningKnob? {
        guard let profile = selectedProfile else { return nil }
        if let focusedKnobID, let match = profile.knobs.first(where: { $0.id == focusedKnobID }) {
            return match
        }
        return profile.knobs.first
    }

    var selectedProfileValidation: ProfileValidationReport? {
        guard let profile = selectedProfile else { return nil }
        return ProfileValidator.validate(profile, unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB)
    }

    func matchedDiscoveredGame(for profileID: String) -> DiscoveredGame? {
        discoveredGames.first(where: { $0.profileID == profileID })
    }

    func selectProfile(_ id: String) {
        selectedProfileID = id
        if let profile = profiles.first(where: { $0.id == id }) {
            focusedKnobID = profile.knobs.first?.id
            activePresetName = profile.presets.first?.name ?? "Custom"
        }
    }

    func setKnobValue(_ value: String, for knobID: String) {
        guard let pIdx = selectedProfileIndex,
              let kIdx = profiles[pIdx].knobs.firstIndex(where: { $0.id == knobID }) else { return }
        profiles[pIdx].knobs[kIdx].currentValue = value
        focusedKnobID = knobID
        activePresetName = "Custom Fork"
    }

    func resetSingleKnob(_ knobID: String) {
        guard let pIdx = selectedProfileIndex else { return }
        if profiles[pIdx].resetKnob(id: knobID) {
            focusedKnobID = knobID
            activePresetName = "Custom Fork"
            log(source: "TUNER", message: "Reset knob '\(knobID)' to baseline.", tone: .neutral)
        }
    }

    func forkSelectedProfilePreset(named name: String) {
        guard let pIdx = selectedProfileIndex else { return }
        let forked = profiles[pIdx].forkCurrentAsPreset(named: name)
        activePresetName = forked.name
        log(source: "PRESET", message: "Forked preset '\(forked.name)' for \(profiles[pIdx].title).", tone: .ready)
    }

    func exportSelectedProfileRecipe() {
        guard let profile = selectedProfile else { return }
        do {
            let json = try ProfileValidator.exportRecipeJSON(for: profile, presetName: activePresetName)
            let panel = NSSavePanel()
            panel.title = "Export Fallacy Tuning Recipe"
            panel.nameFieldStringValue = "\(profile.id)-recipe.json"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try json.write(to: url, atomically: true, encoding: .utf8)
            log(source: "RECIPE", message: "Exported \(profile.title) recipe JSON to \(url.lastPathComponent).", tone: .ready)
        } catch {
            log(source: "RECIPE", message: "Export failed: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func importSelectedProfileRecipe() {
        guard let pIdx = selectedProfileIndex else { return }
        let panel = NSOpenPanel()
        panel.title = "Import Fallacy Tuning Recipe (.json)"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let raw = try String(contentsOf: url, encoding: .utf8)
            let (updated, recipe) = try ProfileValidator.importRecipeJSON(
                raw,
                into: profiles[pIdx],
                unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB
            )
            profiles[pIdx] = updated
            activePresetName = recipe.presetName
            log(source: "RECIPE", message: "Imported validated recipe '\(recipe.presetName)' from \(url.lastPathComponent).", tone: .ready)
        } catch {
            log(source: "RECIPE", message: "Import rejected: \(error.localizedDescription)", tone: .blocked)
            showConsoleDrawer = true
        }
    }

    func applySelectedProfileOrGrant() {
        guard let profile = selectedProfile else { return }
        guard let match = matchedDiscoveredGame(for: profile.id),
              match.isWritable,
              let targetPath = match.configPaths.first else {
            addLibraryFolder()
            return
        }
        do {
            let result = try ProfileApplier.apply(
                profile: profile,
                to: URL(fileURLWithPath: targetPath),
                backupStore: backupStore,
                bookmarks: bookmarks,
                reason: "Apply \(activePresetName) preset"
            )
            snapshots = backupStore.listSnapshots()
            log(
                source: "APPLY",
                message: "Patched \(profile.configFileName) (\(result.diffLines.count) diff lines) with atomic SHA-256 snapshot \(result.snapshot.id).",
                tone: .ready
            )
            showConsoleDrawer = true
        } catch {
            log(source: "APPLY", message: "Apply blocked: \(error.localizedDescription)", tone: .blocked)
            showConsoleDrawer = true
        }
    }

    func applyPreset(_ preset: TuningPreset) {
        guard let pIdx = selectedProfileIndex else { return }
        profiles[pIdx].apply(preset: preset)
        activePresetName = preset.name
        log(source: "TUNER", message: "Staged preset '\(preset.name)' for \(profiles[pIdx].title) (\(profiles[pIdx].modifiedKnobs.count) diffs pending).", tone: .accent)
    }

    func resetSelectedProfile() {
        guard let pIdx = selectedProfileIndex else { return }
        profiles[pIdx].resetAll()
        activePresetName = "Baseline"
        log(source: "TUNER", message: "Reset staged diffs for \(profiles[pIdx].title).", tone: .neutral)
    }

    func refreshTelemetry() {
        if isDemoScreenshotMode {
            snapshot = DemoFixtures.hardwareSnapshot()
            refreshBookmarkedAudits()
            return
        }
        let previousSummary = snapshot.os28Summary
        let fresh = HardwareProbe.capture(bookmarks: bookmarks, includeBookmarkedOS28Audit: false)
        selfAuditReport = MachOAuditor.auditAppBundle(at: Bundle.main.bundleURL)
        snapshot = fresh.replacingOS28Summary(
            OS28FleetSummary(
                scannedBundles: previousSummary.scannedBundles,
                os28ReadyCount: previousSummary.os28ReadyCount,
                rosettaBlockedCount: previousSummary.rosettaBlockedCount,
                selfBundleStatus: selfAuditReport.readiness
            )
        )
        snapshots = backupStore.listSnapshots()
        log(
            source: "PROBE",
            message: "Telemetry refreshed · \(fresh.displays.count) display(s), \(fresh.controllers.count) controller(s), \(snapshot.os28Summary.scannedBundles) audited bundle(s).",
            tone: .ready
        )
    }

    func refreshBookmarkedAudits() {
        if isDemoScreenshotMode {
            auditReports = DemoFixtures.auditReports()
            discoveredGames = DemoFixtures.discoveredGames()
            snapshots = DemoFixtures.snapshots()
            return
        }
        libraryScanGeneration += 1
        let generation = libraryScanGeneration
        let roots = bookmarks
        isLibraryScanInFlight = true
        libraryScanTask?.cancel()
        libraryScanTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                LibraryScanner.discover(roots)
            }.value
            guard let self, generation == self.libraryScanGeneration else { return }
            self.applyLibraryDiscovery(result)
        }
    }

    private func applyLibraryDiscovery(_ result: LibraryDiscoveryResult) {
        auditReports = result.audits
        discoveredGames = result.games
        snapshots = backupStore.listSnapshots()
        snapshot = snapshot.replacingOS28Summary(
            result.os28Summary(selfBundleStatus: selfAuditReport.readiness)
        )
        isLibraryScanInFlight = false
        refreshChatSettings()
        log(
            source: "LIBRARY",
            message: "Library scan finished · \(result.games.count) game(s), \(result.audits.count) audited bundle(s).",
            tone: .ready
        )
    }

    func applyDualSensePack(for game: DiscoveredGame) {
        guard let regPath = game.registryPath else { return }
        do {
            let (snap, preview) = try UniversalPacks.applyDualSenseWinebusPack(
                systemRegURL: URL(fileURLWithPath: regPath),
                gameID: game.profileID ?? game.id,
                gameTitle: game.title,
                backupStore: backupStore,
                bookmarks: bookmarks
            )
            snapshots = backupStore.listSnapshots()
            log(source: "WINEBUS", message: "Applied DualSense XInput triad to \(game.title) (\(preview.diffLines.count) diff lines, backup \(snap.id)).", tone: .ready)
        } catch {
            log(source: "WINEBUS", message: "Failed DualSense pack: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func applyCrossOverHygienePack(for game: DiscoveredGame) {
        guard let confPath = game.bottleConfPath else { return }
        do {
            let (snap, preview) = try UniversalPacks.applyCrossOverHygienePack(
                cxbottleConfURL: URL(fileURLWithPath: confPath),
                gameID: game.profileID ?? game.id,
                gameTitle: game.title,
                isHadronInprocSync: game.isHadronInprocSync,
                backupStore: backupStore,
                bookmarks: bookmarks
            )
            snapshots = backupStore.listSnapshots()
            if let skipped = preview.skippedReason {
                log(source: "HYGIENE", message: skipped, tone: .warn)
            } else if let snap {
                log(source: "HYGIENE", message: "Applied CrossOver WINEMSYNC/HUD hygiene to \(game.title) (backup \(snap.id)).", tone: .ready)
            } else {
                log(source: "HYGIENE", message: "\(game.title) bottle is already compliant.", tone: .ready)
            }
        } catch {
            log(source: "HYGIENE", message: "Failed hygiene pack: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func rollbackSnapshot(_ snap: BackupSnapshot) {
        do {
            let receipt = try backupStore.rollback(snapshotID: snap.id, bookmarks: bookmarks)
            log(
                source: "ROLLBACK",
                message: "Restored \(receipt.restoredFileCount) file(s) (\(receipt.verifiedSHA256Matches) SHA-256 verified), removed \(receipt.removedNewFileCount) new file(s) from \(snap.id).",
                tone: .ready
            )
        } catch {
            log(source: "ROLLBACK", message: "Rollback failed: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func addLibraryFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add Extra Game Library Folder"
        panel.message = "Fallacy already scans common Steam, GOG, CrossOver, and Applications folders. Add a folder only if a game lives somewhere else, such as an external disk."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try bookmarks.add(url)
            refreshBookmarkedAudits()
            lastStatusBanner = "Added \(url.lastPathComponent). Scanning the extra folder."
            log(source: "LIBRARY", message: "Added extra library folder \(url.path).", tone: .ready)
        } catch {
            lastStatusBanner = "Could not add folder: \(error.localizedDescription)"
            log(source: "LIBRARY", message: "Failed to add folder: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func grantFolderForAudit() {
        addLibraryFolder()
    }

    func removeExtraLibraryFolder(path: String) {
        try? bookmarks.remove(URL(fileURLWithPath: path))
        refreshBookmarkedAudits()
        log(source: "LIBRARY", message: "Removed extra library folder \(path).", tone: .neutral)
    }

    func removeBookmark(path: String) {
        removeExtraLibraryFolder(path: path)
    }

    func rawTelemetryJSON() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(snapshot) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    func badgeText(for destination: HUDDestination) -> String? {
        switch destination {
        case .tuner:
            let diffs = selectedProfile?.modifiedKnobs.count ?? 0
            return diffs > 0 ? "\(diffs) pending diffs" : nil
        case .os28Audit:
            if snapshot.os28Summary.rosettaBlockedCount > 0 {
                return "\(snapshot.os28Summary.rosettaBlockedCount) Rosetta blocker(s)"
            }
            if snapshot.os28Summary.scannedBundles > 0 {
                return "\(snapshot.os28Summary.os28ReadyCount) OS28-Ready"
            }
            return "Self arm64 OK"
        case .controllers:
            return snapshot.controllers.isEmpty ? "0 paired" : "\(snapshot.controllers.count) paired"
        case .wasHoss:
            return isAppleIntelligenceAvailable ? "Apple AI Ready" : appleIntelligenceStatus.chipLabel
        case .chatTune:
            return isAppleIntelligenceAvailable ? "Apple AI Ready" : nil
        case .connectChat:
            return "\(MCPServer.tools.count) MCP Tools"
        default:
            return nil
        }
    }

    // MARK: - Was Local Triage (Apple Intelligence) & HOSS Export

    func handleAppleIntelligenceButton() {
        refreshAppleIntelligenceAvailability()
        guard isAppleIntelligenceAvailable else { return }
        openDescriptionsFlow()
    }

    func openDescriptionsFlow() {
        selection = .wasHoss
        showConsoleDrawer = true
        drawerTab = .wasTriage
    }

    func sendWasQuestion(_ overrideQuestion: String? = nil) async {
        refreshAppleIntelligenceAvailability()
        guard isAppleIntelligenceAvailable else { return }
        let q = (overrideQuestion ?? wasInputDraft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isWasThinking else { return }
        if overrideQuestion == nil { wasInputDraft = "" }

        wasMessages.append(WasTriageMessage(role: .user, text: q))
        isWasThinking = true
        defer { isWasThinking = false }

        do {
            let reply = try await wasTriageEngine.diagnose(
                question: q,
                snapshot: snapshot,
                activeProfile: selectedProfile
            )
            wasMessages.append(WasTriageMessage(role: .was, text: reply.text, backend: reply.backend))
            log(source: "WAS", message: "Responded via \(reply.backend.rawValue).", tone: .ready)
        } catch WasTriageError.unavailable {
            refreshAppleIntelligenceAvailability()
            return
        } catch {
            wasMessages.append(
                WasTriageMessage(
                    role: .notice,
                    text: WasTriageConversationCopy.generationFailureNotice(for: error)
                )
            )
            if overrideQuestion == nil {
                wasInputDraft = q
            }
            log(source: "WAS", message: error.localizedDescription, tone: .warn)
        }
    }

    private func startAppleIntelligenceAvailabilityMonitoring() {
        refreshAppleIntelligenceAvailability()
        appleIntelligenceMonitorTask?.cancel()
        appleIntelligenceMonitorTask = Task { [weak self] in
            let notes = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)
            for await _ in notes {
                self?.refreshAppleIntelligenceAvailability()
            }
        }
    }

    private func updateAppleIntelligencePreparingPoll() {
        guard appleIntelligenceStatus == .modelNotReady else {
            appleIntelligencePreparingTask?.cancel()
            appleIntelligencePreparingTask = nil
            return
        }
        guard appleIntelligencePreparingTask == nil else { return }
        appleIntelligencePreparingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.refreshAppleIntelligenceAvailability()
                if self?.appleIntelligenceStatus != .modelNotReady {
                    return
                }
            }
        }
    }

    func exportHossDiagnosticPacket() {
        do {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
            let packet = HossDiagnosticPacket(
                fallacyVersion: version,
                hardware: snapshot,
                auditedBundles: [selfAuditReport] + auditReports,
                discoveredGames: discoveredGames,
                activeProfile: selectedProfile
            )
            let json = try packet.toPrettyJSON()
            let panel = NSSavePanel()
            panel.title = "Export Read-Only HOSS Diagnostic Packet for fallacy-cli"
            panel.nameFieldStringValue = "fallacy-hoss-packet.json"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try json.write(to: url, atomically: true, encoding: .utf8)
            log(source: "HOSS", message: "Exported read-only HOSS packet to \(url.lastPathComponent) for out-of-MAS fallacy-cli handoff.", tone: .ready)
        } catch {
            log(source: "HOSS", message: "HOSS packet export failed: \(error.localizedDescription)", tone: .blocked)
        }
    }

    // MARK: - Chat-driven tuning (Apple Intelligence only)

    var chatMessages: [WasTriageMessage] = []
    var chatInputDraft: String = ""
    var isChatThinking: Bool = false
    var selectedChatGameID: String?
    var selectedChatSettingsPath: String?
    var locatedChatSettings: [LocatedGameSettings] = []
    var pendingChatProposal: ChatTuningProposal?
    private var pendingChatProposalPath: String?
    private var pendingChatProposalGameID: String?
    var lastChatSnapshotID: String?
    var chatNeedsSettingsFile: Bool = false
    var chatUnavailableReason: String?
    var userPointedChatSettingsPath: String?
    var chatConversationByGameID: [String: [ChatTuningTurn]] = [:]
    var chatMessagesByGameID: [String: [WasTriageMessage]] = [:]
    var selectedChatSettingsChoices: [LocatedGameSettings] = []

    var selectedChatGame: DiscoveredGame? {
        if let selectedChatGameID {
            return discoveredGames.first(where: { $0.id == selectedChatGameID })
        }
        return discoveredGames.first
    }

    func refreshChatSettings() {
        locatedChatSettings = GameSettingsLocator.locate(roots: bookmarks, discoveredGames: discoveredGames)
        if selectedChatGameID == nil {
            selectedChatGameID = discoveredGames.first?.id
        }
        let game = selectedChatGame
        if let pointed = userPointedChatSettingsPath, FileManager.default.fileExists(atPath: pointed) {
            let inspected = GameSettingsLocator.inspect(
                path: pointed,
                gameTitle: game?.title ?? URL(fileURLWithPath: pointed).deletingLastPathComponent().lastPathComponent,
                writableHint: true
            )
            if !locatedChatSettings.contains(where: { $0.path == pointed }) {
                locatedChatSettings.append(inspected)
            }
            selectedChatSettingsPath = pointed
            selectedChatSettingsChoices = game.map { GameSettingsLocator.rankedSettingsFiles(for: $0) } ?? [inspected]
            if !selectedChatSettingsChoices.contains(where: { $0.path == pointed }) {
                selectedChatSettingsChoices.append(inspected)
            }
            chatUnavailableReason = inspected.unavailableReason
            chatNeedsSettingsFile = inspected.unavailableReason != nil
            pendingChatProposal = nil
            pendingChatProposalPath = nil
            pendingChatProposalGameID = nil
            return
        }
        let matches: [LocatedGameSettings]
        if let game {
            matches = GameSettingsLocator.rankedSettingsFiles(for: game)
        } else {
            matches = locatedChatSettings
        }
        selectedChatSettingsChoices = matches
        if selectedChatSettingsPath == nil || !(matches.contains(where: { $0.path == selectedChatSettingsPath })) {
            selectedChatSettingsPath = game.flatMap { GameSettingsLocator.preferredSettingsPath(for: $0) }
                ?? matches.first(where: { $0.unavailableReason == nil })?.path
                ?? matches.first?.path
        }
        let chosen = matches.first(where: { $0.path == selectedChatSettingsPath })
            ?? locatedChatSettings.first(where: { $0.path == selectedChatSettingsPath })
        chatUnavailableReason = chosen?.unavailableReason
        let hasReadable = matches.contains(where: { $0.unavailableReason == nil })
        chatNeedsSettingsFile = !hasReadable || chosen?.unavailableReason != nil
        pendingChatProposal = nil
        pendingChatProposalPath = nil
        pendingChatProposalGameID = nil
    }

    func selectChatGame(_ id: String) {
        if let current = selectedChatGameID {
            chatMessagesByGameID[current] = chatMessages
        }
        selectedChatGameID = id
        selectedChatSettingsPath = nil
        userPointedChatSettingsPath = nil
        pendingChatProposal = nil
        pendingChatProposalPath = nil
        pendingChatProposalGameID = nil
        chatMessages = chatMessagesByGameID[id] ?? []
        refreshChatSettings()
    }

    func selectChatSettingsFile(_ path: String) {
        selectedChatSettingsPath = path
        pendingChatProposal = nil
        pendingChatProposalPath = nil
        pendingChatProposalGameID = nil
        refreshChatSettings()
        selectedChatSettingsPath = path
    }

    func addMissingChatGame() {
        let panel = NSOpenPanel()
        panel.title = "Add a Game"
        panel.message = "Pick the game app or the folder that holds its settings."
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let folder = url.pathExtension.lowercased() == "app" ? url : (url.hasDirectoryPath ? url : url.deletingLastPathComponent())
            try bookmarks.add(folder)
            refreshBookmarkedAudits()
            let title = url.pathExtension.lowercased() == "app" ? url.deletingPathExtension().lastPathComponent : folder.lastPathComponent
            if let added = discoveredGames.first(where: { GameCatalog.normalizedTitle($0.title) == GameCatalog.normalizedTitle(title) }) {
                selectChatGame(added.id)
            }
            log(source: "CHAT", message: "Added \(title).", tone: .ready)
        } catch {
            log(source: "CHAT", message: "Could not add that game: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func pointAtChatSettingsFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Game Settings File"
        panel.message = "Fallacy could not find a readable settings file for this game. Pick the text settings file the game actually uses."
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try bookmarks.add(url.deletingLastPathComponent())
            userPointedChatSettingsPath = url.path
            selectedChatSettingsPath = url.path
            refreshBookmarkedAudits()
            refreshChatSettings()
            log(source: "CHAT", message: "Using settings file \(url.lastPathComponent).", tone: .ready)
        } catch {
            log(source: "CHAT", message: "Could not use that file: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func sendChatTuningRequest(_ override: String? = nil) async {
        refreshAppleIntelligenceAvailability()
        guard isAppleIntelligenceAvailable else { return }
        let q = (override ?? chatInputDraft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isChatThinking else { return }
        if override == nil { chatInputDraft = "" }

        chatMessages.append(WasTriageMessage(role: .user, text: q))
        isChatThinking = true
        defer { isChatThinking = false }

        guard let path = selectedChatSettingsPath else {
            chatNeedsSettingsFile = true
            chatMessages.append(WasTriageMessage(role: .notice, text: "Point Fallacy at this game's settings file first."))
            return
        }

        let requestGameID = selectedChatGame?.id ?? "settings"
        let requestPath = path
        do {
            let document = try GameSettingsCodec.load(from: URL(fileURLWithPath: requestPath))
            if !document.isReadable {
                let reason = document.unavailableReason ?? "These settings are binary or encrypted."
                chatUnavailableReason = reason
                chatMessages.append(WasTriageMessage(role: .notice, text: reason))
                return
            }
            let profile = selectedChatGame?.profileID.flatMap { id in profiles.first(where: { $0.id == id }) }
            let gameID = requestGameID
            let others = selectedChatSettingsChoices
                .filter { $0.path != path && $0.unavailableReason == nil }
                .prefix(3)
                .compactMap { try? GameSettingsCodec.load(from: URL(fileURLWithPath: $0.path)) }
            let proposal = try await chatTuningEngine.propose(
                request: q,
                document: document,
                snapshot: snapshot,
                profile: profile,
                conversation: chatConversationByGameID[gameID] ?? [],
                otherDocuments: others
            )
            guard selectedChatGameID == requestGameID || (selectedChatGameID == nil && requestGameID == "settings"),
                  selectedChatSettingsPath == requestPath else {
                chatMessages.append(WasTriageMessage(role: .notice, text: "That proposal was for a different game or settings file, so Fallacy left it unapplied."))
                return
            }
            pendingChatProposal = proposal
            pendingChatProposalPath = requestPath
            pendingChatProposalGameID = requestGameID
            var turns = chatConversationByGameID[gameID] ?? []
            turns.append(ChatTuningTurn(
                request: q,
                summary: proposal.summary,
                changes: proposal.changes.map { "\($0.key) \($0.fromValue)->\($0.toValue)" }
            ))
            chatConversationByGameID[gameID] = Array(turns.suffix(4))
            var reply = proposal.summary
            if proposal.changes.isEmpty {
                reply += " No recognized settings would change."
            } else {
                reply += "\n" + proposal.changes.map(\.plainLanguage).joined(separator: "\n")
            }
            if !proposal.rejected.isEmpty {
                reply += "\nLeft alone: " + proposal.rejected.map(\.message).joined(separator: " ")
            }
            chatMessages.append(WasTriageMessage(role: .was, text: reply, backend: .appleFoundationModels))
        } catch ChatTuningError.unavailable {
            refreshAppleIntelligenceAvailability()
        } catch {
            chatMessages.append(WasTriageMessage(role: .notice, text: "Apple Intelligence could not propose a change. Ask again to retry."))
            if override == nil { chatInputDraft = q }
            log(source: "CHAT", message: error.localizedDescription, tone: .warn)
        }
    }

    func approvePendingChatProposal() {
        guard let proposal = pendingChatProposal, !proposal.changes.isEmpty else { return }
        guard let path = pendingChatProposalPath ?? selectedChatSettingsPath else { return }
        guard pendingChatProposalGameID == nil || pendingChatProposalGameID == (selectedChatGame?.id ?? "settings"),
              path == selectedChatSettingsPath else {
            pendingChatProposal = nil
            pendingChatProposalPath = nil
            pendingChatProposalGameID = nil
            chatMessages.append(WasTriageMessage(role: .notice, text: "That proposal no longer matches the selected game or settings file."))
            return
        }
        do {
            let document = try GameSettingsCodec.load(from: URL(fileURLWithPath: path))
            let updates = Dictionary(proposal.changes.map { ($0.key, $0.toValue) }, uniquingKeysWith: { first, _ in first })
            let game = selectedChatGame
            let profile = game?.profileID.flatMap { id in profiles.first(where: { $0.id == id }) }
            let result = try GameSettingsApplier.apply(
                document: document,
                updates: updates,
                gameID: profile?.id ?? BackupStore.pathSafeID(game?.id ?? "settings"),
                gameTitle: game?.title ?? document.url.deletingLastPathComponent().lastPathComponent,
                backupStore: backupStore,
                bookmarks: bookmarks,
                profile: profile,
                unifiedMemoryGB: snapshot.silicon.unifiedMemoryGB,
                reason: "Approved chat tuning"
            )
            lastChatSnapshotID = result.snapshot.id
            pendingChatProposal = nil
            pendingChatProposalPath = nil
            pendingChatProposalGameID = nil
            snapshots = backupStore.listSnapshots()
            chatMessages.append(WasTriageMessage(role: .was, text: "Saved. You can undo this from Snapshots or with Undo.", backend: .appleFoundationModels))
            log(source: "CHAT", message: "Applied \(result.changes.count) approved setting(s) with backup \(result.snapshot.id).", tone: .ready)
        } catch {
            log(source: "CHAT", message: "Apply blocked: \(error.localizedDescription)", tone: .blocked)
            chatMessages.append(WasTriageMessage(role: .notice, text: error.localizedDescription))
        }
    }

    func dismissPendingChatProposal() {
        pendingChatProposal = nil
        pendingChatProposalPath = nil
        pendingChatProposalGameID = nil
        chatMessages.append(WasTriageMessage(role: .notice, text: "No settings were changed."))
    }

    func undoLastChatApply() {
        guard let snapID = lastChatSnapshotID ?? snapshots.first?.id else { return }
        do {
            let receipt = try backupStore.rollback(snapshotID: snapID, bookmarks: bookmarks)
            snapshots = backupStore.listSnapshots()
            lastChatSnapshotID = nil
            log(source: "CHAT", message: "Undid last chat change (\(receipt.verifiedSHA256Matches) file(s) restored).", tone: .ready)
            chatMessages.append(WasTriageMessage(role: .was, text: "Restored the previous settings file."))
        } catch {
            log(source: "CHAT", message: "Undo failed: \(error.localizedDescription)", tone: .blocked)
        }
    }

    func log(source: String, message: String, tone: FLStatusTone) {
        consoleEntries.append(ConsoleEntry(timestamp: .now, source: source, message: message, tone: tone))
        if consoleEntries.count > 60 {
            consoleEntries.removeFirst(consoleEntries.count - 60)
        }
    }
}
