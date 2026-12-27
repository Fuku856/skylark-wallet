import SwiftUI
import UIKit

/// 9桁のご優待番号を登録するシート（Android 版 AddCodeSheet.kt 準拠）。
public struct AddCodeSheet: View {
    private enum Field: Hashable {
        case code
        case memo
    }

    public let onDismiss: () -> Void
    public let onRegister: (String, String) async throws -> RegisterVoucherUseCase.Result
    public let onRegistered: (String) -> Void
    public let onOpenBatch: (String, String) -> Void

    @FocusState private var focusedField: Field?
    @State private var code = ""
    @State private var memo = ""
    @State private var errorMessage: String?
    @State private var busy = false
    @State private var didInitialFocus = false

    public init(
        onDismiss: @escaping () -> Void,
        onRegister: @escaping (String, String) async throws -> RegisterVoucherUseCase.Result,
        onRegistered: @escaping (String) -> Void,
        onOpenBatch: @escaping (String, String) -> Void
    ) {
        self.onDismiss = onDismiss
        self.onRegister = onRegister
        self.onRegistered = onRegistered
        self.onOpenBatch = onOpenBatch
    }

    private var isReady: Bool {
        CodeNormalizer.isValid(code) && !busy
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("優待券に記載の9桁の英数字を入力してください。ハイフンや空白は自動で取り除きます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField("ご優待番号（9桁）", text: Binding(
                                get: { code },
                                set: { applyText($0, alwaysExtract: false) }
                            ))
                            .focused($focusedField, equals: .code)
                            .font(.title3.monospaced())
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .onSubmit { focusedField = .memo }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground).opacity(0.85)))

                            Button {
                                let text = UIPasteboard.general.string ?? ""
                                applyText(text, alwaysExtract: true)
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.body.weight(.medium))
                                    .frame(width: 28, height: 28)
                            }
                            .skylarkGlassCircleButton()
                            .tint(SkylarkColors.primary)
                            .accessibilityLabel("クリップボードから貼り付け")
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text("\(code.count) / \(CodeNormalizer.codeLength)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    TextField("メモ（任意）", text: Binding(
                        get: { memo },
                        set: { memo = MemoNormalizer.sanitizeInput($0) }
                    ))
                    .focused($focusedField, equals: .memo)
                    .submitLabel(.done)
                    .onSubmit { register() }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground).opacity(0.85)))

                    HStack(spacing: 8) {
                        Spacer()
                        Button {
                            focusedField = nil
                            onDismiss()
                        } label: {
                            Text("キャンセル")
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        Button {
                            register()
                        } label: {
                            Text("登録して照会")
                                .padding(.horizontal, 4)
                                .padding(.vertical, 4)
                        }
                        .skylarkGlassButton(prominent: true)
                        .tint(SkylarkColors.primary)
                        .disabled(!isReady)
                    }
                    .padding(.top, 4)
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("ご優待番号を登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        focusedField = nil
                    } label: {
                        Text("完了")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minWidth: 44, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(SkylarkColors.primary)
                }
                .skylarkHideGlassBackground()
            }
            .task {
                // シート表示トランジションおよび .toolbar(placement: .keyboard) のレイアウト確定を待ってから
                // フォーカスを当てることで、初回表示時からキーボードの「完了」ボタンを確実に表示する。
                guard !didInitialFocus else { return }
                didInitialFocus = true
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, focusedField == nil else { return }
                focusedField = .code
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
    }

    private func applyText(_ raw: String, alwaysExtract: Bool) {
        if alwaysExtract || raw.count > CodeNormalizer.codeLength + 4 || raw.contains("\n") {
            let extracted = CodeExtractor.extract(raw)
            if extracted.count >= 2 {
                focusedField = nil
                onOpenBatch(raw, memo)
                return
            }
            if extracted.count == 1, let single = extracted.first {
                code = single
                errorMessage = nil
                return
            }
        }
        code = String(CodeNormalizer.normalize(raw).prefix(CodeNormalizer.codeLength))
        errorMessage = nil
    }

    private func register() {
        guard isReady else { return }
        focusedField = nil
        busy = true
        Task {
            do {
                let result = try await onRegister(code, memo)
                switch result {
                case let .registered(voucher):
                    onRegistered(voucher.id)
                case .duplicate:
                    errorMessage = "このご優待番号は登録済みです"
                case .invalidFormat:
                    errorMessage = "9桁の半角英数字を入力してください"
                }
            } catch {
                DebugLog.error("voucher", "register failed", error: error)
                errorMessage = "登録できませんでした。もう一度お試しください"
            }
            busy = false
        }
    }
}
