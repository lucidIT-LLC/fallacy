import SwiftUI

/// Fixed 56 pt Liquid Glass symbol-only navigation rail with rich trailing HUD hover tooltips.
struct NavigationRailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 6) {
            // Top abstracted Mac Studio cube emblem (20 pt template glyph).
            VStack(spacing: 4) {
                Image("FallacyGlyph20")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                    .foregroundStyle(FLColor.accentFill)
            }
            .frame(width: 40, height: 40)
            .background(FLColor.accentTint.opacity(0.65), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(FLColor.accentFill.opacity(0.35), lineWidth: 1)
            )
            .padding(.top, 10)
            .padding(.bottom, 6)
            .help("Fallacy\u{2122} by o-MATIC\u{2122} — Game Tuner for Apple Silicon")
            .onTapGesture {
                model.selection = .hud
            }

            // 7 Primary Symbol-Only HUD Destinations (⌘1–⌘7)
            ForEach(HUDDestination.allCases) { dest in
                railButton(for: dest)
            }

            Spacer(minLength: 12)

            Divider()
                .background(FLColor.hairline)
                .padding(.horizontal, 12)

            // Bottom pinned utility controls: Console Drawer (⌘J), Settings (⌘,), About (⌘?)
            utilityButton(
                systemImage: "terminal",
                isActive: model.showConsoleDrawer,
                helpText: "Was / MCP Console (\u{2318}J) — Toggle live diagnostic and MCP bridge drawer."
            ) {
                withAnimation(.snappy(duration: 0.2)) {
                    model.showConsoleDrawer.toggle()
                }
            }

            utilityButton(
                systemImage: "gearshape",
                isActive: false,
                helpText: "Settings (\u{2318},) — Extra library folders and HUD preferences."
            ) {
                openSettings()
            }

            utilityButton(
                systemImage: "questionmark.circle",
                isActive: false,
                helpText: "About Fallacy\u{2122} (\u{2318}?) — Version, license, and trademark details."
            ) {
                openWindow(id: AboutView.windowID)
            }
            .padding(.bottom, 10)
        }
        .frame(width: 56)
        .frame(maxHeight: .infinity)
        .flChromeGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.vertical, 8)
        .padding(.leading, 8)
    }

    private func railButton(for dest: HUDDestination) -> some View {
        let isActive = model.selection == dest
        let isHovered = model.hoveredDestination == dest
        return Button {
            model.selection = dest
        } label: {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? FLColor.accentTint : (isHovered ? FLColor.cardElevated.opacity(0.85) : .clear))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isActive ? FLColor.accentFill.opacity(0.5) : .clear,
                                lineWidth: 1
                            )
                    )

                if isActive {
                    Capsule()
                        .fill(FLColor.accentFill)
                        .frame(width: 2.5, height: 18)
                        .padding(.leading, 2)
                }

                Image(systemName: dest.systemImage)
                    .font(.system(size: 16, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? FLColor.accentFill : FLColor.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: 40, height: 40)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.14)) {
                if inside {
                    model.hoveredDestination = dest
                } else if model.hoveredDestination == dest {
                    model.hoveredDestination = nil
                }
            }
        }
        .help("\(dest.title) (\(dest.shortcutLabel)) — \(dest.purpose)")
        .accessibilityLabel("\(dest.title), \(dest.shortcutLabel)")
        .accessibilityHint(dest.purpose)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func utilityButton(
        systemImage: String,
        isActive: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isActive ? FLColor.accentFill : FLColor.textSecondary)
                .frame(width: 40, height: 34)
                .background(
                    isActive ? FLColor.accentTint : .clear,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

/// Floating tactical HUD tooltip callout anchored beside the 56 pt rail on hover.
struct RailHoverTooltipCard: View {
    let destination: HUDDestination
    let badgeText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: destination.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FLColor.accentFill)
                Text(destination.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(FLColor.textPrimary)
                Spacer(minLength: 8)
                Text(destination.shortcutLabel)
                    .font(.caption2.weight(.bold).monospaced())
                    .foregroundStyle(FLColor.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(FLColor.canvasRecessed, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(FLColor.hairline, lineWidth: 1))
            }
            Text(destination.purpose)
                .font(.caption)
                .foregroundStyle(FLColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let badgeText {
                FLStatusChip(badgeText, tone: .accent)
                    .padding(.top, 2)
            }
        }
        .padding(11)
        .frame(width: 248, alignment: .leading)
        .flCard(cornerRadius: 12, fill: FLColor.cardSurface)
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .allowsHitTesting(false)
    }
}
