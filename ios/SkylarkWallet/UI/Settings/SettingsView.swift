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

private struct ExportedPasswordItem: Identifiable {
    let id = UUID()
    let password: String
    let count: Int
}

private struct SettingsAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// 設定画面（セキュリティ・表示・有効期限通知・バックアップ・規約情報）。
public struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var settingsRepository: SettingsRepository
    let backupManager: BackupManager
    @Bindable var lockViewModel: LockViewModel
    @Bindable var notificationScheduler: ExpiryNotificationScheduler
    let onOpenTerms: () -> Void

    @State private var showingImporter = false
    @State private var pendingImportUrl: URL?
    @State private var importPassword = ""
    @State private var showingImportPasswordPrompt = false
    @State private var showingExportNotice = false
    @State private var showingExporter = false
    @State private var exportDocument = BackupFileDocument(data: Data())
    @State private var exportFilename = BackupManager.defaultFilename()
    @State private var pendingExportedPassword: ExportedPasswordItem?
    @State private var displayedExportedPassword: ExportedPasswordItem?
    @State private var alertItem: SettingsAlert?
    @State private var isWorking = false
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
                        if isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .disabled(isWorking)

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
                        if isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .disabled(isWorking)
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
                Task { await prepareExport() }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("優待券（ご優待番号・バーコード番号・残高・照会結果・メモ）を、1つのファイルに暗号化して保存します。\n\n保存が終わると、ファイルを開くためのパスワードを1度だけ表示します。")
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: .skylarkBackup,
            defaultFilename: exportFilename
        ) { result in
            exportDocument = BackupFileDocument(data: Data())
            switch result {
            case .success:
                displayedExportedPassword = pendingExportedPassword
                pendingExportedPassword = nil
            case let .failure(error):
                pendingExportedPassword = nil
                alertItem = SettingsAlert(
                    title: "バックアップ",
                    message: "ファイルを書き出せませんでした: \(error.localizedDescription)"
                )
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
                    pendingImportUrl = url
                    importPassword = ""
                    showingImportPasswordPrompt = true
                }
            case let .failure(error):
                alertItem = SettingsAlert(
                    title: "バックアップ",
                    message: "ファイルを選択できませんでした: \(error.localizedDescription)"
                )
            }
        }
        .alert("バックアップのパスワードを入力", isPresented: $showingImportPasswordPrompt) {
            TextField("XXXX-XXXX-XXXX-XXXX-XXXX", text: $importPassword)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("復元") {
                let password = importPassword
                importPassword = ""
                Task { await performImport(password: password) }
            }
            Button("キャンセル", role: .cancel) {
                importPassword = ""
                pendingImportUrl = nil
            }
        } message: {
            Text("バックアップを作成したときに表示されたパスワードを入力してください。ハイフンや空白、大文字・小文字は区別しません。")
        }
        .sheet(item: $displayedExportedPassword) { item in
            NavigationStack {
                VStack(spacing: 20) {
                    Text("\(item.count) 枚の優待券を保存しました。\n復元するときに次のパスワードが必要です。")
                        .font(.body)
                        .multilineTextAlignment(.center)
                    Text(item.password)
                        .font(.title3.monospaced().bold())
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                    Text("パスワードはこの画面でしか表示できません。紙に書き留め、ファイルとは別に保管してください。移行が終わったら、ファイルとメモは削除・処分してください。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        displayedExportedPassword = nil
                    } label: {
                        Text("パスワードを書き留めました")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SkylarkColors.primary)
                }
                .padding(24)
                .navigationTitle("パスワードを控えてください")
                .navigationBarTitleDisplayMode(.inline)
            }
            .interactiveDismissDisabled()
            .secureScreen(
                active: true,
                disableScreenshotProtection: s.disableScreenshotProtection
            )
        }
        .alert(
            alertItem?.title ?? "",
            isPresented: Binding(
                get: { alertItem != nil },
                set: { if !$0 { alertItem = nil } }
            ),
            presenting: alertItem
        ) { _ in
            Button("閉じる") { alertItem = nil }
        } message: { item in
            Text(item.message)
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
                alertItem = SettingsAlert(title: "起動時にロック", message: message)
            }
        }
    }

    private func prepareExport() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        lockViewModel.authenticating = true
        let authResult = await BiometricAuth.authenticate(reason: "本人確認のため認証してください")
        lockViewModel.authenticating = false
        switch authResult {
        case .success:
            break
        case .failure(.cancelled):
            return
        case let .failure(.unavailable(message)), let .failure(.failed(message)):
            alertItem = SettingsAlert(title: "バックアップ", message: message)
            return
        }

        do {
            let exported = try await backupManager.createExportData()
            exportDocument = BackupFileDocument(data: exported.data)
            exportFilename = BackupManager.defaultFilename()
            pendingExportedPassword = ExportedPasswordItem(password: exported.password, count: exported.count)
            showingExporter = true
        } catch {
            alertItem = SettingsAlert(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
        }
    }

    private func performImport(password: String) async {
        guard !isWorking else { return }
        guard let url = pendingImportUrl else { return }
        pendingImportUrl = nil
        isWorking = true
        defer { isWorking = false }

        do {
            let summary = try await backupManager.importBackup(from: url, password: password)
            var lines = ["\(summary.added) 枚の優待券を追加しました。"]
            if summary.skippedDuplicate > 0 {
                lines.append("登録済みの \(summary.skippedDuplicate) 枚は飛ばしました。")
            }
            if summary.skippedInvalid > 0 {
                lines.append("ご優待番号が正しくない \(summary.skippedInvalid) 枚は飛ばしました。")
            }
            lines.append("移行が終わったら、バックアップファイルとパスワードのメモは削除・処分してください。")
            alertItem = SettingsAlert(title: "バックアップ", message: lines.joined(separator: "\n"))
        } catch let error as BackupError {
            switch error {
            case .wrongPasswordOrCorrupted:
                alertItem = SettingsAlert(
                    title: "バックアップ",
                    message: "パスワードが違うか、ファイルが壊れています"
                )
            case .notBackupFile:
                alertItem = SettingsAlert(
                    title: "バックアップ",
                    message: "このアプリのバックアップファイルではありません。"
                )
            case .unsupportedVersion:
                alertItem = SettingsAlert(
                    title: "バックアップ",
                    message: "新しいバージョンのアプリで作成されたファイルです。アプリを更新してから読み込んでください。"
                )
            default:
                alertItem = SettingsAlert(
                    title: "バックアップ",
                    message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
                )
            }
        } catch {
            alertItem = SettingsAlert(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
        }
    }
}
