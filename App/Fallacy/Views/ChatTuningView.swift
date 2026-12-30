import SwiftUI
import FallacyKit

/// Tune Chat (⌘8): on-device Apple Intelligence proposes settings changes.
/// Nothing is written until the player approves. Curated Workbench tuning stays available either way.
struct ChatTuningView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var bindableModel = model
        HStack(spacing: 0) {
            chatColumn(draft: $bindableModel.chatInputDraft)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(FLColor.hairline)
                .frame(width: 1)

            reviewColumn
                .frame(width: 340)
                .frame(maxHeight: .infinity)
                .background(FLColor.canvasRecessed)
        }
        .background(FLColor.canvas)
        .onAppear {
            model.refreshChatSettings()
        }
    }

    private func chatColumn(draft: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tune Chat")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(FLColor.textPrimary)
                    Text("Pick a game, say what you want, then approve. Try “make this run smoother” or “make it look better.”")
                        .font(.callout)
                        .foregroundStyle(FLColor.textSecondary)
                }
                Spacer()
                FLStatusChip(
                    model.appleIntelligenceStatus.chipLabel,
                    systemImage: "sparkles",
                    tone: model.isAppleIntelligenceAvailable ? .ready : .neutral
                )
            }

            gameAndFilePickers

            if !model.isAppleIntelligenceAvailable {
                unavailableCard
            } else {
                conversation
                promptBar(draft: draft)
            }
        }
        .padding(18)
    }

    private var gameAndFilePickers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GAME")
                .font(.caption.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(FLColor.textMuted)

            HStack {
                if model.discoveredGames.isEmpty {
                    Text("No games found yet. Scan finishes in the background, or add a game.")
                        .font(.callout)
                        .foregroundStyle(FLColor.textSecondary)
                }
                Spacer()
                Button("Add a Game\u{2026}") {
                    model.addMissingChatGame()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(FLColor.accentText)
            }

            if !model.discoveredGames.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(model.discoveredGames) { game in
                            let active = game.id == (model.selectedChatGameID ?? model.discoveredGames.first?.id)
                            Button {
                                model.selectChatGame(game.id)
                            } label: {
                                Text(game.title)
                                    .font(.caption.weight(active ? .bold : .medium))
                                    .foregroundStyle(active ? FLColor.accentOn : FLColor.textSecondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(active ? FLColor.accentFill : FLColor.cardSurface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(model.isChatThinking)
                            .help(game.rootPath)
                        }
                    }
                }
            }

            if model.selectedChatSettingsChoices.count > 1 {
                Picker("Settings file", selection: Binding(
                    get: { model.selectedChatSettingsPath ?? model.selectedChatSettingsChoices.first?.path ?? "" },
                    set: { model.selectChatSettingsFile($0) }
                )) {
                    ForEach(model.selectedChatSettingsChoices) { file in
                        Text(URL(fileURLWithPath: file.path).lastPathComponent).tag(file.path)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }

            if let path = model.selectedChatSettingsPath {
                Text(path)
                    .font(.caption2.monospaced())
                    .foregroundStyle(FLColor.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if model.selectedChatGame != nil {
                Text("No settings file found yet. You can still pick this game and point Fallacy at the file.")
                    .font(.callout)
                    .foregroundStyle(FLColor.textSecondary)
            }

            if let reason = model.chatUnavailableReason {
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(FLColor.statusWarn)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if model.chatNeedsSettingsFile {
                Button {
                    model.pointAtChatSettingsFile()
                } label: {
                    Label("Choose Settings File\u{2026}", systemImage: "doc.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FLColor.accentOn)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Use this only when Fallacy cannot find a readable settings file.")
            }
        }
        .padding(12)
        .flCard(cornerRadius: 12)
    }

    private var unavailableCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chat tuning is unavailable on this Mac right now.")
                .font(.headline)
                .foregroundStyle(FLColor.textPrimary)
            Text("The five curated profiles and the Workbench still work. Open Workbench to tune those games by hand.")
                .font(.callout)
                .foregroundStyle(FLColor.textSecondary)
            Button("Open Workbench") {
                model.selection = .tuner
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.semibold))
            .foregroundStyle(FLColor.accentText)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .flCard(cornerRadius: 12)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if model.chatMessages.isEmpty {
                        Text("Try “make this run smoother,” “make it look better,” or “a bit less.” Fallacy will only suggest settings it can see.")
                            .font(.callout)
                            .foregroundStyle(FLColor.textSecondary)
                            .padding(10)
                    }
                    ForEach(model.chatMessages) { msg in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(msg.role == .user ? "You" : (msg.role == .notice ? "Note" : "Fallacy"))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(msg.role == .notice ? FLColor.statusWarn : FLColor.accentText)
                            Text(msg.text)
                                .font(.callout)
                                .foregroundStyle(FLColor.textPrimary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .id(msg.id)
                    }
                }
            }
            .onChange(of: model.chatMessages.count) {
                if let last = model.chatMessages.last?.id {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func promptBar(draft: Binding<String>) -> some View {
        HStack(spacing: 8) {
            TextField("Make this run smoother\u{2026}", text: draft)
                .textFieldStyle(.roundedBorder)
                .disabled(model.isChatThinking || model.chatUnavailableReason != nil)
                .onSubmit {
                    Task { await model.sendChatTuningRequest() }
                }
            Button {
                Task { await model.sendChatTuningRequest() }
            } label: {
                Text(model.isChatThinking ? "Thinking\u{2026}" : "Ask")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(FLColor.accentOn)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.isChatThinking || model.chatUnavailableReason != nil)
        }
    }

    private var reviewColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PROPOSED CHANGES")
                .font(.caption.weight(.bold))
                .tracking(1.0)
                .foregroundStyle(FLColor.accentText)

            if let proposal = model.pendingChatProposal, !proposal.changes.isEmpty {
                Text(proposal.summary)
                    .font(.callout)
                    .foregroundStyle(FLColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(proposal.changes) { change in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(change.plainLanguage)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(FLColor.textPrimary)
                        Text("\(change.key): \(change.fromValue) → \(change.toValue)")
                            .font(.caption.monospaced())
                            .foregroundStyle(FLColor.textSecondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .flCard(cornerRadius: 10)
                }

                HStack(spacing: 8) {
                    Button("Don't Apply") {
                        model.dismissPendingChatProposal()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FLColor.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Button("Approve & Apply") {
                        model.approvePendingChatProposal()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(FLColor.accentOn)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(FLColor.accentFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            } else {
                Text("Proposed changes show up here in plain language. Fallacy writes a backup first and does not apply anything until you approve.")
                    .font(.callout)
                    .foregroundStyle(FLColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                model.undoLastChatApply()
            } label: {
                Label("Undo Last Change", systemImage: "arrow.uturn.backward.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FLColor.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(FLColor.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(model.lastChatSnapshotID == nil && model.snapshots.isEmpty)
        }
        .padding(16)
    }
}
