import SwiftUI

enum SkylarkRoute: Hashable {
    case home
    case settings
    case terms
    case termsWeb
    case barcode(voucherId: String?)
    case official(voucherId: String)
}

/// アプリのルートナビゲーションとオーバーレイ統合（Android 版 SkylarkRoot.kt 準拠）。
public struct SkylarkRootView: View {
    @Bindable var container: AppContainer
    @State private var path: [SkylarkRoute] = []

    private var settings: AppSettings { container.settingsRepository.settings }

    public var body: some View {
        ZStack {
            NavigationStack(path: $path) {
                if settings.termsPrompted {
                    homeScreen
                        .navigationDestination(for: SkylarkRoute.self, destination: destinationView)
                } else {
                    termsScreen(isInitial: true)
                        .navigationDestination(for: SkylarkRoute.self, destination: destinationView)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: settings.termsPrompted)
            .sheet(
                item: Binding(
                    get: { container.backupViewModel.pendingImport },
                    set: { if $0 == nil { container.backupViewModel.cancelImport() } }
                ),
                onDismiss: {
                    container.backupViewModel.onImportSheetDismissed()
                }
            ) { _ in
                BackupPasswordInputSheet(
                    wrongPassword: container.backupViewModel.pendingImport?.wrongPassword ?? false,
                    isWorking: container.backupViewModel.isWorking,
                    disableScreenshotProtection: settings.disableScreenshotProtection,
                    onInputChanged: { container.backupViewModel.clearImportError() },
                    onSubmit: { password in
                        Task { await container.backupViewModel.submitImport(password: password) }
                    },
                    onCancel: { container.backupViewModel.cancelImport() }
                )
            }

            if let active = container.refreshViewModel.activeState {
                LookupOverlayView(
                    state: active,
                    termsAgreed: container.refreshViewModel.termsAgreed,
                    callbacks: LookupPageCallbacks(
                        onInputReady: { container.refreshViewModel.onInputReady() },
                        onSubmitting: { container.refreshViewModel.onSubmitting() },
                        onResultPage: { html, url, cookie in
                            container.refreshViewModel.onResultPage(html: html, url: url, cookie: cookie)
                        },
                        onPageProblem: { problem in
                            container.refreshViewModel.onPageProblem(problem)
                        }
                    ),
                    onSkip: { container.refreshViewModel.skip() },
                    onCancel: { container.refreshViewModel.cancel() }
                )
                .secureScreen(
                    active: true,
                    disableScreenshotProtection: settings.disableScreenshotProtection
                )
            }

            ToastBannerOverlay(
                center: container.toastCenter,
                bottomPadding: path.isEmpty && settings.termsPrompted ? 92 : 20
            )
        }
        .onAppear {
            if let error = container.startupError {
                container.toastCenter.show(error, long: true)
            }
        }
        .onChange(of: container.refreshViewModel.pendingEvents) { _, _ in
            drainRefreshEvents()
        }
        .onChange(of: container.batchImportViewModel.sharedText) { _, newText in
            guard newText != nil, settings.termsPrompted, !path.isEmpty else { return }
            path.removeAll()
        }
        .sheet(
            item: Binding(
                get: { container.backupViewModel.displayedExportedPassword },
                set: { if $0 == nil { container.backupViewModel.dismissExportedPassword() } }
            )
        ) { item in
            BackupPasswordDisplaySheet(
                item: item,
                disableScreenshotProtection: settings.disableScreenshotProtection,
                onDone: { container.backupViewModel.dismissExportedPassword() }
            )
        }
        .alert(
            container.backupViewModel.alertMessage?.title ?? "",
            isPresented: Binding(
                get: { container.backupViewModel.alertMessage != nil },
                set: { if !$0 { container.backupViewModel.dismissAlert() } }
            ),
            presenting: container.backupViewModel.alertMessage
        ) { _ in
            Button("閉じる") { container.backupViewModel.dismissAlert() }
        } message: { item in
            Text(item.message)
        }
    }

    private var homeScreen: some View {
        HomeView(
            viewModel: container.homeViewModel,
            batchImport: container.batchImportViewModel,
            settingsRepository: container.settingsRepository,
            lockViewModel: container.lockViewModel,
            toastCenter: container.toastCenter,
            onRefreshOne: { container.refreshViewModel.refreshOne(voucherId: $0) },
            onRefreshAll: { container.refreshViewModel.refreshAll() },
            onRefreshVouchers: { container.refreshViewModel.refreshVouchers(voucherIds: $0) },
            onOpenBarcode: { path.append(.barcode(voucherId: $0)) },
            onOpenSettings: { path.append(.settings) }
        )
    }

    private func termsScreen(isInitial: Bool) -> some View {
        TermsView(
            alreadyAgreed: settings.termsAgreed,
            onOpenTerms: { path.append(.termsWeb) },
            onAgree: {
                container.settingsRepository.setTermsAgreed(true)
                if !isInitial, !path.isEmpty {
                    path.removeLast()
                }
            },
            onDecline: {
                container.settingsRepository.setTermsAgreed(false)
                if !isInitial, !path.isEmpty {
                    path.removeLast()
                }
            }
        )
    }

    @ViewBuilder
    private func destinationView(_ route: SkylarkRoute) -> some View {
        switch route {
        case .home:
            homeScreen
        case .settings:
            SettingsView(
                settingsRepository: container.settingsRepository,
                backupViewModel: container.backupViewModel,
                lockViewModel: container.lockViewModel,
                notificationScheduler: container.notificationScheduler,
                onOpenTerms: { path.append(.terms) }
            )
        case .terms:
            termsScreen(isInitial: false)
        case .termsWeb:
            TermsWebView()
        case let .barcode(voucherId):
            BarcodeView(
                initialVoucherId: voucherId,
                repository: container.voucherRepository,
                order: settings.barcodeOrder,
                autoBrightness: settings.autoBrightness,
                disableScreenshotProtection: settings.disableScreenshotProtection,
                onOpenSaved: { path.append(.official(voucherId: $0)) },
                onOpenLatest: { container.refreshViewModel.refreshOne(voucherId: $0, official: true) }
            )
        case let .official(voucherId):
            OfficialWebView(
                voucherId: voucherId,
                repository: container.voucherRepository,
                disableScreenshotProtection: settings.disableScreenshotProtection
            )
        }
    }

    private func drainRefreshEvents() {
        while let event = container.refreshViewModel.latestEvent {
            switch event {
            case let .updated(voucher, balance):
                let name = voucher.memo.isEmpty ? "優待券" : voucher.memo
                container.toastCenter.show("\(name) の残高を更新しました（\(Format.yen(balance))円）")
            case let .batchFinished(succeeded, total):
                container.toastCenter.show("\(succeeded) / \(total) 枚を更新しました")
            case let .failed(message, detail, canRetry, batchProgress):
                var lines = [message]
                if let detail, !detail.isEmpty { lines.append(detail) }
                if let bp = batchProgress {
                    lines.append("\(bp.succeeded) / \(bp.total) 枚を更新しました")
                }
                container.toastCenter.show(
                    lines.joined(separator: "\n"),
                    actionLabel: canRetry ? "再試行" : nil,
                    long: canRetry,
                    action: canRetry ? { container.refreshViewModel.retry() } : nil
                )
            case let .openOfficial(voucherId):
                path.append(.official(voucherId: voucherId))
            case .termsRequired:
                path.append(.terms)
            }
            container.refreshViewModel.consumeEvent()
        }
    }
}
