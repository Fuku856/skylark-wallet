import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension UTType {
    static let skylarkBackup = UTType(exportedAs: "app.skylark.wallet.backup", conformingTo: .data)
}

private struct BackupFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.skylarkBackup, .data] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private let repositoryUrl = URL(string: "https://github.com/Fuku856/skylark-wallet")!

/// 設定画面（セキュリティ・表示・有効期限通知・バックアップ・規約情報・GitHub）。
public struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var settingsRepository: SettingsRepository
    @Bindable var backupViewModel: BackupViewModel
    @Bindable var lockViewModel: LockViewModel
    @Bindable var notificationScheduler: ExpiryNotificationScheduler
    let onOpenTerms: () -> Void

    @State private var showingImporter = false
    @State private var showingExportNotice = false
    @State private var biometricAlertMessage: String?
    @State private var showingNotificationDeniedAlert = false
    @State private var isUpdatingNotification = false

    private var s: AppSettings { settingsRepository.settings }
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    public var body: some View {
        Form {
            Section("セキュリティ") {
                Toggle(
                    isOn: Binding(
                        get: { s.biometricLock && lockViewModel.canAuthenticate },
                        set: { enabled in handleBiometricToggle(enabled) }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("起動時にロック")
                        Text(
                            lockViewModel.canAuthenticate
                                ? "生体認証またはパスコードで解除します"
                                : "この端末では生体認証・パスコードが設定されていません"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .disabled(!lockViewModel.canAuthenticate)
            }

            Section("表示") {
                Picker("テーマ", selection: Binding(
                    get: { s.themeMode },
                    set: { settingsRepository.setThemeMode($0) }
                )) {
                    Text("システム既定").tag(ThemeMode.system)
                    Text("ライト").tag(ThemeMode.light)
                    Text("ダーク").tag(ThemeMode.dark)
                }

                Toggle(
                    isOn: Binding(
                        get: { s.autoBrightness },
                        set: { settingsRepository.setAutoBrightness($0) }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("バーコード表示時に明るさを最大にする")
                        Text("バーコード表示時に自動で最大輝度にします")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("バーコードの表示順", selection: Binding(
                    get: { s.barcodeOrder },
                    set: { settingsRepository.setBarcodeOrder($0) }
                )) {
                    Text("期限が近い順").tag(BarcodeOrder.expiry)
                    Text("残高が少ない順").tag(BarcodeOrder.balance)
                }
            }

            Section("通知") {
                Toggle(
                    isOn: Binding(
                        get: { s.expiryNotification },
                        set: { enabled in handleNotificationToggle(enabled) }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("有効期限の通知")
                        Text("期限の30日前と7日前にお知らせします（サイトにはアクセスしません）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(isUpdatingNotification)

                if s.expiryNotification && notificationScheduler.authorizationState == .denied {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("端末の設定で通知がオフになっています。お知らせを受け取るには通知を許可してください。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("設定を開く") {
                            openSystemNotificationSettings()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }

            Section("バックアップ") {
                Button {
                    showingExportNotice = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("バックアップを作成")
                            Text("機種変更のために、優待券を暗号化したファイルに保存します")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if backupViewModel.isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .disabled(backupViewModel.isWorking)

                Button {
                    showingImporter = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("バックアップから復元")
                            Text("「バックアップを作成」で保存したファイルから優待券を読み込みます")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if backupViewModel.isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .disabled(backupViewModel.isWorking)
            }

            Section("情報") {
                Button(action: onOpenTerms) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("サイトの利用規約")
                                .foregroundStyle(.primary)
                            Text(s.termsAgreed ? "同意済み" : "未同意（照会できません）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("データの保存")
                    Text("ご優待番号・バーコード番号・照会結果は Keychain で保護した鍵（AES-256-GCM）で暗号化して保存します。データは端末の外に出ません。機種変更のときは「バックアップを作成」で新しい端末に移せます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    openURL(repositoryUrl)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("GitHub")
                                .foregroundStyle(.primary)
                            Text(repositoryUrl.absoluteString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
            }

            Section {
                VStack(spacing: 4) {
                    Text("Skylark Wallet")
                        .font(.footnote.weight(.semibold))
                    Text("v\(appVersion)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Copyright (c) 2026 Fuku856")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("設定")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            lockViewModel.refreshCapability()
            Task { await notificationScheduler.refreshAuthorizationStatus() }
        }
        .alert("通知が許可されていません", isPresented: $showingNotificationDeniedAlert) {
            Button("設定を開く") {
                openSystemNotificationSettings()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("有効期限のお知らせを受け取るには、端末の設定から Skylark Wallet の通知を許可してください。")
        }
        .alert("バックアップを作成", isPresented: $showingExportNotice) {
            Button("保存先を選ぶ") {
                Task { await backupViewModel.startExport() }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("優待券（ご優待番号・バーコード番号・残高・照会結果・メモ）を、1つのファイルに暗号化して保存します。\n\n保存が終わると、ファイルを開くためのパスワードを1度だけ表示します。")
        }
        .fileExporter(
            isPresented: $backupViewModel.showingExporter,
            document: BackupFileDocument(data: backupViewModel.pendingExportData ?? Data()),
            contentType: .skylarkBackup,
            defaultFilename: backupViewModel.exportFilename
        ) { result in
            backupViewModel.clearExportBuffer()
            Task { @MainActor in
                // ファイル保存ピッカーの dismiss アニメーション完了を待ってからシートを表示する
                try? await Task.sleep(for: .milliseconds(350))
                backupViewModel.handleExporterCompletion(result)
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.skylarkBackup, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                if let url = urls.first {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        backupViewModel.selectImportFile(url)
                    }
                }
            case let .failure(error):
                let nsError = error as NSError
                if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
                    return
                }
                backupViewModel.alertMessage = BackupViewModel.AlertMessage(
                    title: "バックアップ",
                    message: "ファイルを選択できませんでした: \(error.localizedDescription)"
                )
            }
        }
        .alert(
            "起動時にロック",
            isPresented: Binding(
                get: { biometricAlertMessage != nil },
                set: { if !$0 { biometricAlertMessage = nil } }
            )
        ) {
            Button("閉じる") { biometricAlertMessage = nil }
        } message: {
            Text(biometricAlertMessage ?? "")
        }
    }

    private func handleNotificationToggle(_ enabled: Bool) {
        guard !isUpdatingNotification else { return }
        isUpdatingNotification = true
        Task {
            defer { isUpdatingNotification = false }
            let ok = await notificationScheduler.setEnabled(enabled)
            if enabled && !ok {
                showingNotificationDeniedAlert = true
            }
        }
    }

    private func openSystemNotificationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private func handleBiometricToggle(_ enabled: Bool) {
        if !enabled {
            settingsRepository.setBiometricLock(false)
            return
        }
        Task {
            lockViewModel.authenticating = true
            let result = await BiometricAuth.authenticate(reason: "ロックを解除できることを確かめるため、認証してください")
            lockViewModel.authenticating = false
            switch result {
            case .success:
                lockViewModel.unlocked = true
                settingsRepository.setBiometricLock(true)
            case .failure(.cancelled):
                break
            case let .failure(.unavailable(message)), let .failure(.failed(message)):
                biometricAlertMessage = message
            }
        }
    }
}
