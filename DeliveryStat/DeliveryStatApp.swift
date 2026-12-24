import SwiftUI

@main
struct DeliveryStatApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var accountStore: AccountStore
    @StateObject private var syncCoordinator: SyncCoordinator

    @Environment(\.scenePhase) private var scenePhase

    init() {
        let client = SupabaseConfig.client
        _accountStore = StateObject(wrappedValue: AccountStore(client: client))
        _syncCoordinator = StateObject(wrappedValue: SyncCoordinator(client: client))
    }

    private func syncDevModeAccess() {
        appState.applySessionDevModeAccess(
            userID: accountStore.session?.user.id,
            isTester: accountStore.isDevModeTester
        )
    }

    var body: some Scene {
        WindowGroup {
            LaunchGateView()
                .environmentObject(appState)
                .environmentObject(accountStore)
                .environmentObject(syncCoordinator)
                .onOpenURL { url in
                    Task { @MainActor in
                        _ = GoogleSignInCoordinator.handle(url)
                    }
                }
                .onAppear {
                    appState.activate()
                    GoogleSignInCoordinator.configureIfNeeded()
                    syncCoordinator.bind(appState: appState, accountStore: accountStore)
                    syncDevModeAccess()
                }
                .onChange(of: accountStore.session?.user.id) { _, _ in
                    syncDevModeAccess()
                }
                .onChange(of: accountStore.isDevModeTester) { _, _ in
                    syncDevModeAccess()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            appState.handleScenePhase(phase)

            if phase == .active {
                Task {
                    await syncCoordinator.sync(reason: .foreground)
                }
            }
        }
    }
}
