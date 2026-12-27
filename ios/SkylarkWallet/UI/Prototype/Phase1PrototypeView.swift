import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let skylarkBackup = UTType(exportedAs: "app.skylark.wallet.backup", conformingTo: .data)
}

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.skylarkBackup, .data] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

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

/// Phase 1 実機検証用プロトタイプ画面。
/// Phase 2〜3 で本番の HomeView / BarcodeView / SettingsView 等に置き換える。
public struct Phase1PrototypeView: View {
    private enum Field: Hashable {
        case code
        case memo
    }

    @Bindable private var container: AppContainer
    @FocusState private var focusedField: Field?
    @State private var vouchers: [Voucher] = []
    @State private var inputCode = ""
    @State private var inputMemo = ""
    @State private var statusMessage: String?

    @State private var showingImporter = false
    @State private var pendingImportUrl: URL?
    @State private var importPassword = ""
    @State private var showingImportPasswordPrompt = false

    @State private var showingExporter = false
    @State private var exportDocument = BackupDocument(data: Data())
    @State private var exportFilename = BackupManager.defaultFilename()
    @State private var pendingExportedPassword: ExportedPasswordItem?
    @State private var displayedExportedPassword: ExportedPasswordItem?

    @State private var selectedBarcodeVoucher: Voucher?

    private var disableScreenshotProtection: Bool {
        container.settingsRepository.settings.disableScreenshotProtection
    }

    public init(container: AppContainer) {
        self.container = container
    }

    public var body: some View {
        ZStack {
            NavigationStack {
                List {
                    if let startupError = container.startupError {
                        Section {
                            Text(startupError)
                                .foregroundStyle(.red)
                                .font(.footnote)
                        }
                    }

                    Section("Phase 1 検証用コントロール") {
                        Toggle(
                            "サイトの利用規約に同意する（照会用）",
                            isOn: Binding(
                                get: { container.settingsRepository.settings.termsAgreed },
                                set: { container.settingsRepository.setTermsAgreed($0) }
                            )
                        )
                        Toggle(
                            "デバッグログ出力（os.Logger）",
                            isOn: Binding(
                                get: { container.settingsRepository.settings.debugLog },
                                set: { container.settingsRepository.setDebugLog($0) }
                            )
                        )
                        Toggle(
                            "スクショ保護を無効化（不具合時用）",
                            isOn: Binding(
                                get: { container.settingsRepository.settings.disableScreenshotProtection },
                                set: { container.settingsRepository.setDisableScreenshotProtection($0) }
                            )
                        )
                        let diag = SecureScreenDiagnostics.shared
                        Text("保護状態: \(diag.lastCanvasClassName) / スクショ検知: \(diag.screenshotDetectedCount)回")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Section("9桁コード登録（単一 / 貼付抽出）") {
                        TextField("9桁の英数字（ハイフン可）", text: $inputCode)
                            .focused($focusedField, equals: .code)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { focusedField = nil }
                        TextField("メモ（任意）", text: $inputMemo)
                            .focused($focusedField, equals: .memo)
                            .submitLabel(.done)
                            .onSubmit { focusedField = nil }
                        HStack {
                            Button("登録して照会") {
                                focusedField = nil
                                Task { await addSingle(andRefresh: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("登録のみ") {
                                focusedField = nil
                                Task { await addSingle(andRefresh: false) }
                            }
                            .buttonStyle(.bordered)
                            Button("貼付抽出") {
                                focusedField = nil
                                Task { await pasteAndExtract() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Section("バックアップ（Android .skwb 互換）") {
                        Button("バックアップから復元（.skwb）") {
                            focusedField = nil
                            showingImporter = true
                        }
                        Button("バックアップを作成（.skwb）") {
                            focusedField = nil
                            Task { await prepareExport() }
                        }
                    }

                    Section("登録済み優待券（\(vouchers.count)枚）") {
                        if vouchers.isEmpty {
                            Text("未登録です。上の欄から9桁番号を登録するか、.skwb を復元してください。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Button("すべて更新（期限の近い順・5秒間隔）") {
                                focusedField = nil
                                container.refreshViewModel.refreshAll()
                            }
                            ForEach(vouchers) { voucher in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(voucher.memo.isEmpty ? "優待券" : voucher.memo)
                                            .font(.headline)
                                        Text("末尾 \(voucher.last3)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        if let balance = voucher.balance {
                                            Text("\(balance)円")
                                                .font(.headline.monospacedDigit())
                                        } else {
                                            Text("未照会")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    if let bc = voucher.barcode13 {
                                        Text("JAN-13: \(bc)")
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    if let err = voucher.lastError, !err.isEmpty {
                                        Text(err)
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                    }
                                    HStack(spacing: 12) {
                                        Button("照会") {
                                            focusedField = nil
                                            container.refreshViewModel.refreshOne(voucherId: voucher.id)
                                        }
                                        .buttonStyle(.bordered)
                                        if voucher.barcode13 != nil {
                                            Button("バーコード") {
                                                focusedField = nil
                                                selectedBarcodeVoucher = voucher
                                            }
                                            .buttonStyle(.bordered)
                                        }
                                        Spacer()
                                        Button("削除", role: .destructive) {
                                            focusedField = nil
                                            Task { try? await container.deleteVoucher(id: voucher.id) }
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if let statusMessage {
                        Section("最新ステータス") {
                            Text(statusMessage)
                                .font(.footnote)
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle("Skylark Wallet (iOS P1)")
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("完了") {
                            focusedField = nil
                        }
                    }
                }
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
                    disableScreenshotProtection: disableScreenshotProtection
                )
            }
        }
        .task {
            for await list in container.voucherRepository.observeVouchers() {
                vouchers = list.sorted(by: Voucher.expiryOrder)
            }
        }
        .onChange(of: container.refreshViewModel.pendingEvents) { _, _ in
            drainEvents()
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
                statusMessage = "ファイル選択に失敗しました: \(error.localizedDescription)"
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
            Text("ハイフンや空白、大文字・小文字は区別しません。")
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: .skylarkBackup,
            defaultFilename: exportFilename
        ) { result in
            // 書き出し完了・キャンセルを問わずメモリ上の暗号化バイナリ参照を即クリアする
            exportDocument = BackupDocument(data: Data())
            switch result {
            case .success:
                statusMessage = "バックアップを書き出しました。表示されるパスワードを控えてください。"
                displayedExportedPassword = pendingExportedPassword
                pendingExportedPassword = nil
            case let .failure(error):
                pendingExportedPassword = nil
                statusMessage = "書き出しに失敗しました: \(error.localizedDescription)"
            }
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
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Text("パスワードはこの画面でしか表示できません。紙に書き留め、ファイルとは別に保管してください。移行が終わったらファイルとメモは削除・処分してください。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("パスワードを書き留めました") {
                        displayedExportedPassword = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                }
                .padding(24)
                .navigationTitle("パスワードを控えてください")
                .navigationBarTitleDisplayMode(.inline)
            }
            .interactiveDismissDisabled()
            .secureScreen(
                active: true,
                disableScreenshotProtection: disableScreenshotProtection
            )
        }
        .sheet(item: $selectedBarcodeVoucher) { voucher in
            NavigationStack {
                VStack(spacing: 20) {
                    Text(voucher.memo.isEmpty ? "優待券" : voucher.memo)
                        .font(.title2.bold())
                    if let balance = voucher.balance {
                        Text("\(balance)円")
                            .font(.largeTitle.bold().monospacedDigit())
                    }
                    if let bc = voucher.barcode13 {
                        Ean13BarcodeView(code: bc)
                            .padding(.horizontal)
                    }
                    Spacer()
                }
                .padding(.top, 32)
                .navigationTitle("バーコード")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("閉じる") { selectedBarcodeVoucher = nil }
                    }
                }
            }
            .secureScreen(
                active: true,
                disableScreenshotProtection: disableScreenshotProtection
            )
        }
    }

    private func drainEvents() {
        while let event = container.refreshViewModel.latestEvent {
            switch event {
            case let .updated(voucher, balance):
                statusMessage = "\(voucher.memo.isEmpty ? "優待券" : voucher.memo) の残高を更新しました（\(balance)円）"
            case let .batchFinished(succeeded, total):
                statusMessage = "\(succeeded) / \(total) 枚を更新しました"
            case let .failed(message, detail, _, _):
                statusMessage = [message, detail].compactMap { $0 }.joined(separator: "\n")
            case .openOfficial:
                statusMessage = "公式画面表示（Phase 3 で実装予定）"
            case .termsRequired:
                statusMessage = "照会するには上の「サイトの利用規約に同意する」を ON にしてください。"
            }
            container.refreshViewModel.consumeEvent()
        }
    }

    private func addSingle(andRefresh: Bool) async {
        let result = try? await container.registerVoucher(rawCode: inputCode, memo: inputMemo)
        switch result {
        case let .registered(voucher):
            inputCode = ""
            inputMemo = ""
            statusMessage = "登録しました（末尾 \(voucher.last3)）"
            if andRefresh {
                container.refreshViewModel.refreshOne(voucherId: voucher.id)
            }
        case .invalidFormat:
            statusMessage = "9桁の半角英数字を入力してください。"
        case .duplicate:
            statusMessage = "このご優待番号は登録済みです。"
        case nil:
            statusMessage = "登録に失敗しました。"
        }
    }

    private func pasteAndExtract() async {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            statusMessage = "クリップボードにテキストがありません。"
            return
        }
        let extracted = CodeExtractor.extract(text)
        guard !extracted.isEmpty else {
            statusMessage = "クリップボードから9桁番号が見つかりませんでした。"
            return
        }
        let result = try? await container.registerVouchers(codes: extracted, memo: inputMemo)
        if let result {
            statusMessage = "\(result.registered.count)件を登録しました（重複スキップ \(result.skippedDuplicate)件）"
        }
    }

    private func prepareExport() async {
        let authResult = await BiometricAuth.authenticate(reason: "バックアップを作成するための本人確認")
        switch authResult {
        case .success:
            break
        case .failure(.cancelled):
            return
        case let .failure(.unavailable(message)), let .failure(.failed(message)):
            statusMessage = message
            return
        }

        do {
            let exported = try await container.backupManager.createExportData()
            exportDocument = BackupDocument(data: exported.data)
            exportFilename = BackupManager.defaultFilename()
            pendingExportedPassword = ExportedPasswordItem(password: exported.password, count: exported.count)
            showingExporter = true
        } catch {
            statusMessage = "バックアップ作成に失敗しました: \(DebugLog.causeChain(error))"
        }
    }

    private func performImport(password: String) async {
        guard let url = pendingImportUrl else { return }
        pendingImportUrl = nil
        do {
            let summary = try await container.backupManager.importBackup(from: url, password: password)
            statusMessage = "復元完了: 追加 \(summary.added)件 / 重複 \(summary.skippedDuplicate)件 / 不正 \(summary.skippedInvalid)件"
        } catch let error as BackupError {
            switch error {
            case .wrongPasswordOrCorrupted:
                statusMessage = "パスワードが違うか、ファイルが壊れています。"
            case .notBackupFile:
                statusMessage = "このアプリのバックアップファイルではありません。"
            case .unsupportedVersion:
                statusMessage = "新しいバージョンのバックアップ形式です。"
            default:
                statusMessage = "復元に失敗しました。"
            }
        } catch {
            statusMessage = "復元に失敗しました: \(DebugLog.causeChain(error))"
        }
    }
}
