import SwiftUI
import WidgetKit

// MARK: - Settings

struct SettingsView: View {
    @Binding var selectedTab: AppTab

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var syncCoordinator: SyncCoordinator
    @Environment(\.openURL) private var openURL

    private let repositoryURL = URL(string: "https://github.com/viktoreory/delivery-stat-ios-build")
    private let openStreetMapURL = URL(string: "https://www.openstreetmap.org")
    private let supportEmailURL = URL(string: "mailto:viktor.eory@protonmail.com")

    @State private var showResetConfirmation = false
    @State private var showDevUnlock = false
    @State private var showAuth = false
    @State private var showDeleteAccountConfirmation = false
    @State private var accountMessage: String?
    @State private var accountError: String?
    @State private var diagnosticsMessage: String?

    private var hapticsBinding: Binding<Bool> {
        Binding(
            get: { appState.state.settings.hapticsEnabled },
            set: { appState.setHaptics($0) }
        )
    }

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard appState.isDevMode else { return short }
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(
                    eyebrow: "Beállítások",
                    title: "Testreszabás",
                    trailingIcon: "gearshape"
                )

                userSettings

                shiftSettings

                dataSettings

                aboutSettings

                devSettings

                if DevControl.isAvailable, !appState.isDevMode {
                    Button {
                        showDevUnlock = true
                    } label: {
                        Label("Developer Mode", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .buttonStyle(GlassWideButtonStyle(tint: AppTheme.amber))
                }

                Text("DeliveryStat - 2026")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, AppLayout.scrollBottomInset)
        }
        .onAppear {
            syncCoordinator.refreshDiagnosticsOnAppear()
        }
        .background(AppBackground())
        .confirmationDialog(
            "Minden műszak törlése",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Összes törlése", role: .destructive) {
                appState.resetShifts()
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("Minden műszak, útvonal és leadás véglegesen törlődik. A beállítások megmaradnak.")
        }
        .sheet(isPresented: $showDevUnlock) {
            DevModePasswordSheet { password in
                appState.unlockDevMode(password: password)
            }
        }
        .sheet(isPresented: $showAuth) {
            AuthView(mode: .settings) { _ in
                showAuth = false
            }
            .environmentObject(accountStore)
        }
        .confirmationDialog(
            "Felhasználó törlése",
            isPresented: $showDeleteAccountConfirmation,
            titleVisibility: .visible
        ) {
            Button("Felhasználó törlése", role: .destructive) {
                deleteAccount()
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("A felhőfiók, a szinkronizált műszakok és az ehhez a fiókhoz tartozó helyi másolatok véglegesen törlődnek.")
        }
    }

    // MARK: User

    @ViewBuilder
    private var userSettings: some View {
        SettingsGroup(title: "Felhasználó 💼") {
            if accountStore.isSignedIn {
                signedInUserRows
            } else {
                signedOutUserRows
            }

            if appState.state.quarantinedShifts.count > 0 {
                Hairline()
                    .padding(.leading, 47)

                HStack(spacing: 13) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.amber)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AppTheme.amber.opacity(0.12))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Korábbi fiók helyi műszakjai")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.textPrimary)

                        Text("\(appState.state.quarantinedShifts.count) műszak ehhez a fiókhoz nem kerül fel a felhőbe. Törölheted őket az eszközről.")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)
                }
                .padding(.vertical, 9)

                Hairline()
                    .padding(.leading, 47)

                Button(role: .destructive) {
                    syncCoordinator.discardQuarantinedShifts()
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.danger)
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(AppTheme.danger.opacity(0.12))
                            )

                        Text("Korábbi műszakok törlése")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.danger)

                        Spacer()
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if accountStore.sessionExpired, !accountStore.isSignedIn {
                Hairline()
                    .padding(.leading, 47)

                HStack(spacing: 13) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.amber)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AppTheme.amber.opacity(0.12))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("A munkamenet lejárt")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.textPrimary)

                        Text("Jelentkezz be újra, hogy a felhőmentés és a szinkronizálás folytatódjon.")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)
                }
                .padding(.vertical, 9)
            }

            if let accountMessage {
                Hairline()
                    .padding(.leading, 47)

                Text(accountMessage)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.green)
                    .padding(.vertical, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let accountError {
                Hairline()
                    .padding(.leading, 47)

                Text(accountError)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.danger)
                    .padding(.vertical, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if DevControl.isAvailable, appState.isDevMode {
                diagnosticsBlock
            }
        }
    }

    // MARK: Diagnostics

    /// Sync + App Group state, shown in the app so a sideloaded build can be
    /// diagnosed without a Mac (Console.app) or the device log (#43).
    @ViewBuilder
    private var diagnosticsBlock: some View {
        let diagnostics = syncCoordinator.diagnostics

        Hairline()
            .padding(.leading, 47)

        VStack(alignment: .leading, spacing: 5) {
            Text("Diagnosztika")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)

            diagnosticLine("App Group", diagnostics.appGroupAvailable ? "elérhető ✅" : "NEM érhető el ❌")
            diagnosticLine(
                "Tároló",
                diagnostics.storeUsesFile ? "közös fájl (App Group)" : "UserDefaults (csak ez az app)"
            )
            diagnosticLine("Fiók", shortID(diagnostics.lastUserID))
            diagnosticLine(
                "Karantén",
                "\(diagnostics.quarantinedCount) műszak, \(diagnostics.quarantineOwners.count) gazda-bejegyzés"
            )
            diagnosticLine("Dirty", "\(diagnostics.dirtyCount)")
            diagnosticLine("Feltöltött jelölés", "\(diagnostics.uploadedCount)")
            diagnosticLine("Utolsó szinkron", diagnostics.lastSyncedAt.map { AppFormat.time($0) } ?? "–")
            diagnosticLine("Utolsó hiba", diagnostics.lastError ?? "–")

            if let diagnosticsMessage {
                Text(diagnosticsMessage)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.green)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 9)

        Hairline()
            .padding(.leading, 47)

        Button {
            WidgetCenter.shared.reloadAllTimelines()
            diagnosticsMessage = "Widget frissítés kérve"
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                diagnosticsMessage = nil
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.green)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AppTheme.green.opacity(0.12))
                    )

                Text("Widget frissítése most")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer()
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func diagnosticLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 118, alignment: .leading)

            Text(value)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }

    /// First 8 characters of a UUID, enough to tell two accounts apart.
    private func shortID(_ id: UUID?) -> String {
        guard let id else { return "–" }
        return String(id.uuidString.prefix(8))
    }

    @ViewBuilder
    private var signedOutUserRows: some View {
        Button {
            accountError = nil
            accountMessage = nil
            showAuth = true
        } label: {
            SettingsRow(
                icon: "person.badge.key.fill",
                title: "Regisztráció/Bejelentkezés 🔐",
                detail: "Mentés és szinkronizálás aktiválása",
                value: nil,
                tint: AppTheme.green
            )
        }
        .buttonStyle(.plain)

        Hairline()
            .padding(.leading, 47)

        HStack(spacing: 13) {
            Image(systemName: "icloud.slash.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.danger)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(AppTheme.danger.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Mentés és szinkronizálás")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("Jelentkezz be, hogy az adataid biztonságban legyenek a felhőben.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            StatusBadge(text: "Nincs felhőmentés", tint: AppTheme.danger, icon: "xmark")
        }
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var signedInUserRows: some View {
        HStack(spacing: 13) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.green)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(AppTheme.green.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(accountStore.email ?? "Bejelentkezve")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)

                Text(accountStore.providerName)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }

            Spacer(minLength: 8)

            StatusBadge(
                text: syncStatusText,
                tint: syncStatusTint,
                icon: syncStatusIcon
            )
        }
        .padding(.vertical, 9)

        Hairline()
            .padding(.leading, 47)

        Button {
            Task {
                await syncCoordinator.sync(reason: .manual)
            }
        } label: {
            SettingsRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Most szinkronizál",
                detail: syncDetail,
                value: nil,
                tint: syncStatusTint
            )
        }
        .buttonStyle(.plain)
        .disabled(syncCoordinator.status == .syncing)
        .opacity(syncCoordinator.status == .syncing ? 0.6 : 1)

        Hairline()
            .padding(.leading, 47)

        Button {
            Task {
                await accountStore.signOut()
                accountMessage = "Kijelentkeztél. A helyi műszakok megmaradtak."
                accountError = nil
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.amber)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AppTheme.amber.opacity(0.12))
                    )

                Text("Kijelentkezés")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer()
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        Hairline()
            .padding(.leading, 47)

        Button(role: .destructive) {
            showDeleteAccountConfirmation = true
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.danger)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AppTheme.danger.opacity(0.12))
                    )

                Text("Felhasználó törlése")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.danger)

                Spacer()
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var syncStatusText: String {
        switch syncCoordinator.status {
        case .syncing: return "Szinkronizálás…"
        case .error: return "Hiba ❌"
        case .disabled: return "Inaktív"
        case .idle, .synced: return "Aktív ✅"
        }
    }

    private var syncStatusIcon: String {
        switch syncCoordinator.status {
        case .syncing: return "arrow.triangle.2.circlepath"
        case .error: return "xmark"
        case .disabled: return "xmark"
        case .idle, .synced: return "checkmark"
        }
    }

    private var syncStatusTint: Color {
        switch syncCoordinator.status {
        case .error, .disabled: return AppTheme.danger
        default: return AppTheme.green
        }
    }

    private var syncDetail: String {
        switch syncCoordinator.status {
        case .error(let message):
            return message
        case .syncing:
            if let progress = syncCoordinator.progress {
                return "Feltöltés \(Int(progress * 100))%"
            }
            return "Kapcsolódás a felhőhöz…"
        case .synced(let date):
            let value = syncCoordinator.lastSyncedAt ?? date
            return "Utolsó szinkron: \(AppFormat.hungaryTime(value))"
        case .idle:
            guard let last = syncCoordinator.lastSyncedAt else { return "Készen áll" }
            return "Utolsó szinkron: \(AppFormat.hungaryTime(last))"
        case .disabled:
            return "Jelentkezz be a szinkronizáláshoz"
        }
    }

    private func deleteAccount() {
        Task {
            do {
                try await accountStore.deleteAccount()

                // The local rows belonged to the deleted account: drop them and
                // the journal so they can never be migrated into the next
                // account that signs in on this device.
                appState.clearLocalShifts()
                syncCoordinator.clearJournal()

                accountMessage = "A felhasználó törölve. A helyi műszakok is törlődtek."
                accountError = nil
            } catch {
                accountError = error.localizedDescription
                accountMessage = nil
            }
        }
    }

    // MARK: App settings

    private var shiftSettings: some View {
        SettingsGroup(title: "Alkalmazás beállítások") {
            HStack(spacing: 13) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.green)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AppTheme.green.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Rezgés visszajelzés")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Felvétel és leadás rögzítésekor")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                Toggle("", isOn: hapticsBinding)
                    .labelsHidden()
                    .tint(AppTheme.green)
            }
            .padding(.vertical, 9)

            Hairline()
                .padding(.leading, 47)

            Button {
                appState.openSystemSettings()
            } label: {
                SettingsRow(
                    icon: "location.fill",
                    title: "Helyhozzáférés és GPS követés",
                    detail: "Amíg a műszak aktív, az app háttérben is méri a távot.",
                    value: appState.permissionTitle,
                    tint: permissionTint
                )
            }
            .buttonStyle(.plain)

            if DevControl.isAvailable, appState.isDevMode {
                Hairline()
                    .padding(.leading, 47)

                HStack(spacing: 13) {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.green)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AppTheme.green.opacity(0.12))
                        )

                    Text("Téma")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Spacer(minLength: 8)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.green, AppTheme.amber],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 74, height: 16)
                        .overlay(
                            Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )
                        .accessibilityLabel("Jelenlegi téma színei")
                }
                .padding(.vertical, 9)
                .accessibilityElement(children: .combine)

                Hairline()
                    .padding(.leading, 47)

                SettingsRow(
                    icon: "ruler.fill",
                    title: "Mértékegységek",
                    detail: "Távolság és pénz",
                    value: "km · Ft",
                    tint: AppTheme.amber
                )
            }
        }
    }

    private var permissionTint: Color {
        switch appState.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return AppTheme.green
        case .denied, .restricted: return AppTheme.danger
        default: return AppTheme.amber
        }
    }

    // MARK: Data

    private var dataSettings: some View {
        SettingsGroup(title: "Adatok") {
            if let loadError = appState.stateLoadError {
                HStack(alignment: .top, spacing: 13) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.danger)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AppTheme.danger.opacity(0.12))
                        )

                    Text(loadError)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 9)

                Hairline()
                    .padding(.leading, 47)
            }

            Button {
                selectedTab = .history
            } label: {
                SettingsRow(
                    icon: "clock.arrow.circlepath",
                    title: "Mentett műszakok",
                    detail: "Helyben, az eszközön tárolva",
                    value: "\(appState.state.allShifts.count)",
                    tint: AppTheme.green
                )
            }
            .buttonStyle(.plain)

            Hairline()
                .padding(.leading, 47)

            Button(role: .destructive) {
                showResetConfirmation = true
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.danger)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AppTheme.danger.opacity(0.12))
                        )

                    Text("Minden műszak törlése")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.danger)

                    Spacer()
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: DevMode

    @ViewBuilder
    private var devSettings: some View {
        if DevControl.isAvailable, appState.isDevMode {
            SettingsGroup(title: "Developer Mode") {
                HStack(spacing: 13) {
                    Image(systemName: "wrench.and.screwdriver.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.amber)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(AppTheme.amber.opacity(0.12))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("DevMode aktív")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.textPrimary)

                        Text("Szimulált GPS, teleport és rendelésjelölés a térképen.")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    StatusBadge(text: "ON", tint: AppTheme.amber, icon: "bolt.fill")
                }
                .padding(.vertical, 9)

                Hairline()
                    .padding(.leading, 47)

                Button(role: .destructive) {
                    appState.quitDevMode()
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.danger)
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(AppTheme.danger.opacity(0.12))
                            )

                        Text("Quit DevMode")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.danger)

                        Spacer()
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: About

    private var aboutSettings: some View {
        SettingsGroup(title: "Névjegy") {
            Button {
                if let supportEmailURL { openURL(supportEmailURL) }
            } label: {
                SettingsRow(
                    icon: "envelope.fill",
                    title: "E-Mail",
                    detail: "Ha segítségre lenne szükséged az applikációval kapcsolatban, vagy csak lenne egy ötleted/észrevételed, egyetlen érintéssel, máris felveheted velünk a kapcsolatot!",
                    tint: AppTheme.amber
                )
            }
            .buttonStyle(.plain)

            Hairline()
                .padding(.leading, 47)

            Button {
                if let openStreetMapURL { openURL(openStreetMapURL) }
            } label: {
                SettingsRow(
                    icon: "map.fill",
                    title: "Térkép adatok",
                    detail: "© OpenStreetMap közreműködők",
                    tint: AppTheme.green
                )
            }
            .buttonStyle(.plain)

            Hairline()
                .padding(.leading, 47)

            Button {
                if let repositoryURL { openURL(repositoryURL) }
            } label: {
                SettingsRow(
                    icon: "info.circle.fill",
                    title: "Verziószám",
                    value: version,
                    tint: AppTheme.green
                )
            }
            .buttonStyle(.plain)
        }
    }

}

// MARK: - DevMode password

private struct DevModePasswordSheet: View {
    /// Returns true when the password was accepted.
    let onSubmit: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var showError = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.amber)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AppTheme.amber.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Developer Mode")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Enter the test-phase password")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(.ultraThinMaterial)
                                .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bezárás")
            }

            SecureField("Password", text: $password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)
                .focused($isFocused)
                .submitLabel(.go)
                .onSubmit(submit)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AppTheme.background.opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            showError ? AppTheme.danger.opacity(0.7) : AppTheme.border,
                            lineWidth: 1
                        )
                )
                .onChange(of: password) { _, value in
                    if !value.isEmpty { showError = false }
                }

            if showError {
                Label("Incorrect password", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.danger)
            }

            Button(action: submit) {
                Label("Unlock DevMode", systemImage: "lock.open.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.amber)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(GlassBackground(cornerRadius: 16, tint: AppTheme.amber))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.amber.opacity(0.35), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(password.isEmpty)
            .opacity(password.isEmpty ? 0.55 : 1)

            Spacer(minLength: 0)
        }
        .padding(20)
        .background(AppBackground())
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
        .onAppear { isFocused = true }
    }

    private func submit() {
        guard !password.isEmpty else { return }

        let entered = password
        showError = false

        if onSubmit(entered) {
            dismiss()
        } else {
            password = ""
            showError = true
            isFocused = true
        }
    }
}

// MARK: - Group

private struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(AppTheme.textTertiary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content
            }
            .padding(.horizontal, 16)
            .background(
                GlassBackground(cornerRadius: 22, tint: AppTheme.green)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(AppTheme.green.opacity(0.14), lineWidth: 1)
            )
        }
    }
}

// MARK: - Preview

#Preview {
    SettingsView(selectedTab: .constant(.settings))
        .environmentObject(AppState())
        .environmentObject(AccountStore(client: nil))
        .environmentObject(SyncCoordinator(client: nil))
        .preferredColorScheme(.dark)
}
