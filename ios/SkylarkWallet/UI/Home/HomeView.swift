import SwiftUI
import UIKit

/// 本番ホーム画面（Android 版 HomeScreen.kt 準拠）。
public struct HomeView: View {
    @Bindable var viewModel: HomeViewModel
    @Bindable var batchImport: BatchImportViewModel
    @Bindable var settingsRepository: SettingsRepository
    @Bindable var lockViewModel: LockViewModel
    @Bindable var toastCenter: ToastCenter
    let onRefreshOne: (String) -> Void
    let onRefreshAll: () -> Void
    let onRefreshVouchers: ([String]) -> Bool
    let onOpenBarcode: (String?) -> Void
    let onOpenSettings: () -> Void

    @State private var usedExpanded = false
    @State private var revealed = false
    @State private var showAdd = false
    @State private var showSecretSettings = false
    @State private var didTriggerSettingsLongPress = false
    @State private var editingVoucher: Voucher?
    @State private var editingMemo = ""
    @State private var deletingVoucher: Voucher?
    @State private var confirmingDeleteUnreadable = false
    @State private var revealingVoucher: Voucher?

    private var state: HomeUiState { viewModel.state }
    private var disableScreenshotProtection: Bool {
        settingsRepository.settings.disableScreenshotProtection
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    heroHeader

                    if state.unreadable > 0 {
                        unreadableNotice
                    }

                    if state.loading {
                        ProgressView()
                            .padding(.vertical, 32)
                    } else if state.active.isEmpty && state.used.isEmpty {
                        emptyState
                    } else {
                        ForEach(state.active) { voucher in
                            VoucherCardView(
                                voucher: voucher,
                                now: state.now,
                                revealed: revealed,
                                onRefresh: { onRefreshOne(voucher.id) },
                                onShowBarcode: { onOpenBarcode(voucher.id) },
                                onEditMemo: {
                                    editingMemo = voucher.memo
                                    editingVoucher = voucher
                                },
                                onDelete: { deletingVoucher = voucher },
                                onRevealCode: { authenticateAndReveal(voucher) }
                            )
                        }

                        if !state.used.isEmpty {
                            usedSection
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .background(SkylarkColors.pageBackground)
            .refreshable {
                onRefreshAll()
            }

            floatingToolbar
        }
        .navigationTitle("Skylark Wallet")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // 標準ツールバーボタン（iOS 26 で標準 Liquid Glass 適用）。長押しで裏設定を開く
                Button {
                    if didTriggerSettingsLongPress {
                        didTriggerSettingsLongPress = false
                        return
                    }
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        didTriggerSettingsLongPress = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        showSecretSettings = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            didTriggerSettingsLongPress = false
                        }
                    }
                )
                .accessibilityLabel("設定")
            }
        }
        .task {
            viewModel.startObserving()
        }
        .onAppear {
            if !state.loading {
                revealed = true
            }
        }
        .onChange(of: state.loading, initial: true) { _, loading in
            if !loading && !revealed {
                revealed = true
            }
        }
        .task(id: batchImport.sharedText) {
            guard let text = batchImport.sharedText else { return }
            batchImport.sharedText = nil
            await openBatch(rawText: text, memo: "")
        }
        .onChange(of: batchImport.registeredEvents) { _, _ in
            while let result = batchImport.consumeRegisteredEvent() {
                let count = result.voucherIds.count
                if count == 0 {
                    toastCenter.show("見つかった \(result.skippedDuplicate) 件のご優待番号はすべて登録済みです")
                } else if result.startRefresh && onRefreshVouchers(result.voucherIds) {
                    continue
                } else {
                    toastCenter.show("\(count)枚のご優待番号を登録しました")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddCodeSheet(
                onDismiss: { showAdd = false },
                onRegister: { code, memo in
                    try await viewModel.register(code: code, memo: memo)
                },
                onRegistered: { id in
                    showAdd = false
                    onRefreshOne(id)
                },
                onOpenBatch: { rawText, memo in
                    showAdd = false
                    Task { await openBatch(rawText: rawText, memo: memo) }
                }
            )
        }
        .sheet(
            isPresented: Binding(
                get: { batchImport.preview != nil },
                set: { if !$0 { batchImport.close() } }
            )
        ) {
            if let preview = batchImport.preview {
                BatchAddSheet(
                    preview: preview,
                    disableScreenshotProtection: disableScreenshotProtection,
                    onSelectionChange: { batchImport.select($0) },
                    onMemoChange: { batchImport.updateMemo($0) },
                    onDismiss: { batchImport.close() },
                    onRegister: { batchImport.register(startRefresh: $0) }
                )
            }
        }
        .sheet(item: $revealingVoucher) { voucher in
            CodeRevealSheet(
                voucher: voucher,
                disableScreenshotProtection: disableScreenshotProtection,
                onDismiss: { revealingVoucher = nil }
            )
        }
        .sheet(isPresented: $showSecretSettings, onDismiss: {
            didTriggerSettingsLongPress = false
        }) {
            SecretSettingsSheet(
                debugLogEnabled: settingsRepository.settings.debugLog,
                onToggleDebugLog: { settingsRepository.setDebugLog($0) },
                disableScreenshotProtection: settingsRepository.settings.disableScreenshotProtection,
                onToggleDisableScreenshotProtection: { settingsRepository.setDisableScreenshotProtection($0) },
                onDismiss: {
                    didTriggerSettingsLongPress = false
                    showSecretSettings = false
                }
            )
        }
        .alert("メモを編集", isPresented: Binding(
            get: { editingVoucher != nil },
            set: { if !$0 { editingVoucher = nil } }
        )) {
            TextField("メモ（任意）", text: Binding(
                get: { editingMemo },
                set: { editingMemo = MemoNormalizer.sanitizeInput($0) }
            ))
            Button("保存") {
                if let target = editingVoucher {
                    viewModel.updateMemo(id: target.id, memo: editingMemo)
                }
                editingVoucher = nil
            }
            Button("キャンセル", role: .cancel) {
                editingVoucher = nil
            }
        }
        .alert(
            "優待券を削除",
            isPresented: Binding(
                get: { deletingVoucher != nil },
                set: { if !$0 { deletingVoucher = nil } }
            ),
            presenting: deletingVoucher
        ) { voucher in
            Button("削除", role: .destructive) {
                viewModel.delete(id: voucher.id)
                deletingVoucher = nil
            }
            Button("キャンセル", role: .cancel) {
                deletingVoucher = nil
            }
        } message: { voucher in
            Text("「\(voucher.memo.isEmpty ? "優待券" : voucher.memo)」（末尾 \(voucher.last3)）を削除します。保存したバーコードも消えます。")
        }
        .alert("読み込めない券を削除", isPresented: $confirmingDeleteUnreadable) {
            Button("削除", role: .destructive) {
                viewModel.deleteUnreadable()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("読み込めない \(state.unreadable) 枚の優待券を削除します。")
        }
    }

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("総残高")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SkylarkColors.onPrimaryContainer)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                RollingYenView(
                    amount: revealed ? state.total : 0,
                    font: .system(size: 46, weight: .bold)
                )
                .foregroundStyle(SkylarkColors.onPrimaryContainer)
                Text("円")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(SkylarkColors.onPrimaryContainer)
            }
            Text(
                state.lastUpdatedAt.map { "最終更新 \(Format.dateTime($0))" }
                    ?? "まだ照会していません"
            )
            .font(.subheadline)
            .foregroundStyle(SkylarkColors.onPrimaryContainer.opacity(0.85))

            if state.expiringSoonTotal > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption)
                    Text("30日以内に失効 \(Format.yen(state.expiringSoonTotal))円（\(state.expiringSoonCount)枚）")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(SkylarkColors.onErrorContainer)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(SkylarkColors.errorContainer))
                .padding(.top, 6)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(SkylarkColors.primaryContainer)
        )
    }

    private var unreadableNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(state.unreadable) 枚の優待券を読み込めませんでした。端末の暗号鍵が無効になったため、保存した番号を復元できません。削除してから、お手元の番号で登録し直してください。")
                .font(.subheadline)
                .foregroundStyle(SkylarkColors.onErrorContainer)
            HStack {
                Spacer()
                Button {
                    confirmingDeleteUnreadable = true
                } label: {
                    Text("読み込めない券を削除")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(SkylarkColors.onErrorContainer)
                .padding(.vertical, -8)
                .padding(.trailing, -12)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(SkylarkColors.errorContainer)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("優待券が登録されていません")
                .font(.headline)
            Text("「追加」から9桁のご優待番号を登録すると、残高とバーコードを取得できます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 48)
        .padding(.horizontal, 24)
    }

    private var usedSection: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    usedExpanded.toggle()
                }
            } label: {
                HStack {
                    Text("使用済み（\(state.used.count)）")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(usedExpanded ? 180 : 0))
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if usedExpanded {
                ForEach(state.used) { voucher in
                    VoucherCardView(
                        voucher: voucher,
                        now: state.now,
                        revealed: revealed,
                        onRefresh: { onRefreshOne(voucher.id) },
                        onShowBarcode: { onOpenBarcode(voucher.id) },
                        onEditMemo: {
                            editingMemo = voucher.memo
                            editingVoucher = voucher
                        },
                        onDelete: { deletingVoucher = voucher },
                        onRevealCode: { authenticateAndReveal(voucher) }
                    )
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var floatingToolbar: some View {
        SkylarkGlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    Button {
                        showAdd = true
                    } label: {
                        Label("追加", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.leading, 22)
                            .padding(.trailing, 18)
                            .padding(.vertical, 14)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(SkylarkColors.primary)

                    Button {
                        onRefreshAll()
                    } label: {
                        Label("更新", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .padding(.leading, 18)
                            .padding(.trailing, 22)
                            .padding(.vertical, 14)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(state.active.isEmpty ? Color.secondary : SkylarkColors.primary)
                    .disabled(state.active.isEmpty)
                }
                .skylarkGlassCapsule(interactive: true)

                if state.hasBarcode {
                    Button {
                        onOpenBarcode(nil)
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(SkylarkColors.onPrimary)
                            .frame(width: 40, height: 40)
                    }
                    .skylarkGlassCircleButton(prominent: true)
                    .tint(SkylarkColors.primary)
                    .accessibilityLabel("バーコード")
                }
            }
        }
        .padding(.bottom, 16)
    }

    private func openBatch(rawText: String, memo: String) async {
        let preview = await batchImport.open(rawText: rawText, memo: memo)
        if preview.candidates.isEmpty {
            if preview.duplicateCount > 0 {
                toastCenter.show("見つかった \(preview.duplicateCount) 件のご優待番号はすべて登録済みです")
            } else {
                toastCenter.show("テキストからご優待番号が見つかりませんでした")
            }
        }
    }

    private func authenticateAndReveal(_ voucher: Voucher) {
        Task {
            lockViewModel.authenticating = true
            defer { lockViewModel.authenticating = false }
            let result = await BiometricAuth.authenticate(reason: "番号を表示するには認証してください")
            switch result {
            case .success:
                revealingVoucher = voucher
            case .failure(.cancelled):
                break
            case let .failure(.unavailable(message)), let .failure(.failed(message)):
                toastCenter.show(message)
            }
        }
    }
}
