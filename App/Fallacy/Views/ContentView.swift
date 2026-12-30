import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack(alignment: .topLeading) {
            FLColor.canvas
                .ignoresSafeArea()

            HStack(spacing: 0) {
                NavigationRailView()

                VStack(spacing: 0) {
                    TelemetryStripView()

                    activeDestinationView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    WasConsoleDrawerView()
                }
            }

            // Floating rich hover tooltip anchored cleanly to the right of the 56 pt Liquid Glass rail.
            if let hovered = model.hoveredDestination,
               let index = HUDDestination.allCases.firstIndex(of: hovered) {
                RailHoverTooltipCard(
                    destination: hovered,
                    badgeText: model.badgeText(for: hovered)
                )
                .offset(x: 74, y: CGFloat(66 + index * 46))
                .transition(.opacity.combined(with: .move(edge: .leading)))
                .zIndex(50)
            }
        }
    }

    @ViewBuilder
    private var activeDestinationView: some View {
        switch model.selection {
        case .hud:
            HUDOverviewView()
        case .tuner:
            WorkbenchView()
        case .os28Audit:
            OS28AuditView()
        case .controllers:
            ControllersView()
        case .snapshots:
            SnapshotsView()
        case .wasHoss:
            WasAndHossView()
        case .connectChat:
            ConnectChatPanel()
        case .chatTune:
            ChatTuningView()
        }
    }
}
