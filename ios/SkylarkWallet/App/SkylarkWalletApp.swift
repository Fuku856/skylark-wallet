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

    /// `skylarkwallet://import?text=...` または `.skwb` ファイル URL を受け取って振り分ける。
    private func handleOpenUrl(_ url: URL) {
        guard let action = IncomingUrlRouter.parse(url) else { return }
        switch action {
        case let .importText(trimmed):
            DebugLog.log("share", "received url scheme import")
            container.batchImportViewModel.sharedText = trimmed
        case let .importBackupFile(fileUrl):
            DebugLog.log("backup", "received skwb file url")
            container.backupViewModel.selectImportFile(fileUrl)
        }
    }
}
