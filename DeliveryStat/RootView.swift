import SwiftUI

// MARK: - Tabs

enum AppTab: String, CaseIterable, Identifiable {
    case map
    case history
    case statistics
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .map: return "Térkép"
        case .history: return "Előzmények"
        case .statistics: return "Statisztika"
        case .settings: return "Beállítások"
        }
    }

    var icon: String {
        switch self {
        case .map: return "map"
        case .history: return "clock.arrow.circlepath"
        case .statistics: return "chart.bar"
        case .settings: return "slider.horizontal.3"
        }
    }

    var selectedIcon: String {
        switch self {
        case .map: return "map.fill"
        case .history: return "clock.fill"
        case .statistics: return "chart.bar.fill"
        case .settings: return "slider.horizontal.3"
        }
    }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var syncCoordinator: SyncCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: AppTab = .map
    @State private var showSyncBubble = false
    @State private var didPresentBubble = false
    @State private var bubbleDismissTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            AppBackground()

            // Full-screen page: the map (or any page) runs all the way behind
            // the floating glass tab bar instead of stopping above a solid
            // bottom strip.
            currentPage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            CustomTabBar(selection: $selectedTab)
                .padding(.horizontal, 18)
                .padding(.bottom, 6)
                .zIndex(10)
        }
        .overlay(alignment: .top) {
            if showSyncBubble {
                SyncStatusBubble(isSignedIn: accountStore.isSignedIn) {
                    dismissBubble()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(20)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await presentLaunchBubbleIfNeeded()
        }
        .onDisappear {
            bubbleDismissTask?.cancel()
        }
    }

    // MARK: Launch bubble

    @MainActor
    private func presentLaunchBubbleIfNeeded() async {
        guard !didPresentBubble else { return }
        didPresentBubble = true

        while accountStore.isRestoring {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }

        showBubble()

        let seconds: UInt64 = accountStore.isSignedIn ? 6 : 10
        bubbleDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            dismissBubble()
        }
    }

    @MainActor
    private func showBubble() {
        if reduceMotion {
            showSyncBubble = true
        } else {
            withAnimation(.easeOut(duration: 0.28)) {
                showSyncBubble = true
            }
        }
    }

    @MainActor
    private func dismissBubble() {
        bubbleDismissTask?.cancel()

        if reduceMotion {
            showSyncBubble = false
        } else {
            withAnimation(.easeInOut(duration: 0.22)) {
                showSyncBubble = false
            }
        }
    }

    @ViewBuilder
    private var currentPage: some View {
        switch selectedTab {
        case .map:
            MapView()
        case .history:
            HistoryView()
        case .statistics:
            StatisticsView()
        case .settings:
            SettingsView(selectedTab: $selectedTab)
        }
    }
}

// MARK: - Bottom navigation

struct CustomTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: selection == tab ? tab.selectedIcon : tab.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(height: 22)

                        Text(tab.title)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selection == tab ? AppTheme.amber : AppTheme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if selection == tab {
                            GlassBackground(cornerRadius: 18, tint: AppTheme.amber, interactive: true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selection == tab ? AccessibilityTraits.isSelected : [])
            }
        }
        .padding(6)
        .background(
            GlassBackground(cornerRadius: 26, tint: AppTheme.amber)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(AppTheme.amber.opacity(0.18), lineWidth: 1)
        )
    }
}

// MARK: - Preview

#Preview {
    RootView()
        .environmentObject(AppState())
        .environmentObject(AccountStore(client: nil))
        .environmentObject(SyncCoordinator(client: nil))
}
