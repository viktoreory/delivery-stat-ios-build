import SwiftUI

// MARK: - Tabs

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case history
    case statistics
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .history: return "History"
        case .statistics: return "Statistics"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .history: return "clock.arrow.circlepath"
        case .statistics: return "chart.bar"
        case .settings: return "slider.horizontal.3"
        }
    }

    var selectedIcon: String {
        switch self {
        case .home: return "house.fill"
        case .history: return "clock.fill"
        case .statistics: return "chart.bar.fill"
        case .settings: return "slider.horizontal.3"
        }
    }
}

// MARK: - Root

struct RootView: View {
    @State private var selectedTab: AppTab = .home

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 0) {
                currentPage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                CustomTabBar(selection: $selectedTab)
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var currentPage: some View {
        switch selectedTab {
        case .home:
            HomeView()
        case .history:
            HistoryView()
        case .statistics:
            StatisticsView()
        case .settings:
            SettingsView()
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
                    }
                    .foregroundStyle(selection == tab ? AppTheme.amber : AppTheme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if selection == tab {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(AppTheme.amber.opacity(0.10))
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
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(AppTheme.surface.opacity(0.97))
                .shadow(color: .black.opacity(0.28), radius: 20, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(AppTheme.border.opacity(0.8), lineWidth: 1)
        )
    }
}

// MARK: - Preview

#Preview {
    RootView()
}
