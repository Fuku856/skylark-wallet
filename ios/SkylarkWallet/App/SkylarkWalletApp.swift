import SwiftUI

@main
struct SkylarkWalletApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var container = AppContainer()

    private var settings: AppSettings { container.settingsRepository.settings }

    var body: some Scene {
        WindowGroup {
            Group {
                if settings.biometricLock && container.lockViewModel.canAuthenticate && !container.lockViewModel.unlocked {
                    LockView(
                        authenticating: container.lockViewModel.authenticating,
                        onUnlock: { container.lockViewModel.authenticateForUnlock() }
                    )
                } else {
                    SkylarkRootView(container: container)
                }
            }
            .preferredColorScheme(settings.themeMode.colorScheme)
            .tint(SkylarkColors.primary)
            .onAppear {
                AppPrivacyShield.shared.install()
                container.lockViewModel.refreshCapability()
                container.lockViewModel.unlockIfDisabled(biometricLock: settings.biometricLock)
                container.notificationScheduler.startObserving()
                Task { await container.notificationScheduler.resync() }
            }
            .onChange(of: settings.biometricLock) { _, enabled in
                container.lockViewModel.unlockIfDisabled(biometricLock: enabled)
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    container.lockViewModel.refreshCapability()
                    container.lockViewModel.unlockIfDisabled(biometricLock: settings.biometricLock)
                    container.homeViewModel.refreshNow()
                    Task {
                        await container.notificationScheduler.refreshAuthorizationStatus()
                        await container.notificationScheduler.resync()
                    }
                case .background:
                    if settings.biometricLock && !container.lockViewModel.authenticating {
                        container.lockViewModel.lock()
                        container.refreshViewModel.cancel()
                    }
                default:
                    break
                }
            }
            .onOpenURL { url in
                handleOpenUrl(url)
            }
        }
    }

    /// `skylarkwallet://import?text=...` からテキストを受け取る（App ID 1 消費で完結する案A）。
    private func handleOpenUrl(_ url: URL) {
        guard url.scheme?.lowercased() == "skylarkwallet",
              url.host?.lowercased() == "import",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawText = components.queryItems?.first(where: { $0.name == "text" })?.value
        else { return }
        let trimmed = String(rawText.prefix(CodeExtractor.maxInputLength))
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        DebugLog.log("share", "received url scheme import")
        container.batchImportViewModel.sharedText = trimmed
    }
}
