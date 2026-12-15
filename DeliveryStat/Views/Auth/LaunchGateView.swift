import SwiftUI

// MARK: - Launch gate

/// Decides between splash, the first-launch auth screen and the main app.
struct LaunchGateView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var syncCoordinator: SyncCoordinator

    @AppStorage("deliveryStat.hasCompletedAuthGate") private var hasCompletedAuthGate = false

    @State private var isReady = false
    @State private var showAuthGate = false
    @State private var hasStarted = false

    var body: some View {
        ZStack {
            AppBackground()

            if !isReady {
                SplashView()
                    .transition(.opacity)
            } else if showAuthGate {
                AuthView(mode: .gate) { skipped in
                    hasCompletedAuthGate = true
                    showAuthGate = false

                    if !skipped, accountStore.isSignedIn {
                        Task { await syncCoordinator.sync(reason: .launch) }
                    }
                }
                .transition(.opacity)
            } else {
                RootView()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await start()
        }
    }

    @MainActor
    private func start() async {
        guard !hasStarted else { return }
        hasStarted = true

        let began = Date()
        await accountStore.restoreSession()

        // Keep the splash visible for a moment so a fast session restore does
        // not flash the auth gate.
        while Date().timeIntervalSince(began) < 0.8 {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        if accountStore.isSignedIn {
            hasCompletedAuthGate = true
        }

        withAnimation(.easeInOut(duration: 0.22)) {
            isReady = true
            showAuthGate = !hasCompletedAuthGate && !accountStore.isSignedIn
        }

        if accountStore.isSignedIn {
            await syncCoordinator.sync(reason: .launch)
        }
    }
}

// MARK: - Splash

private struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(AppTheme.green.opacity(0.10))
                    .frame(width: 118, height: 118)
                    .blur(radius: 12)
                    .scaleEffect(pulse ? 1.04 : 0.96)

                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
                    .scaleEffect(pulse ? 1.04 : 0.96)
            }
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text("DeliveryStat")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("Műszaknapló és felhőmentés")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }

            ProgressView()
                .tint(AppTheme.green)
                .padding(.top, 4)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("DeliveryStat betöltése")
    }
}

// MARK: - Preview

#Preview {
    LaunchGateView()
        .environmentObject(AppState())
        .environmentObject(AccountStore(client: nil))
        .environmentObject(SyncCoordinator(client: nil))
        .preferredColorScheme(.dark)
}
