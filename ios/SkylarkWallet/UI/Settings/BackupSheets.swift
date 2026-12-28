import SwiftUI

/// 書き出し後のパスワードを1度だけ表示する保護付きシート。
/// 確認チェックボックスを ON にしないと閉じられない。
public struct BackupPasswordDisplaySheet: View {
    public let item: BackupViewModel.ExportedPassword
    public let disableScreenshotProtection: Bool
    public let onDone: () -> Void

    @State private var noted = false

    public init(
        item: BackupViewModel.ExportedPassword,
        disableScreenshotProtection: Bool,
        onDone: @escaping () -> Void
    ) {
        self.item = item
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onDone = onDone
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 20) {
                        Text("\(item.count) 枚の優待券を保存しました。\n復元するときに次のパスワードが必要です。")
                            .font(.body)
                            .multilineTextAlignment(.center)

                        Text(item.password)
                            .font(.title3.monospaced().bold())
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))

                        Text("パスワードはこの画面でしか表示できません。紙に書き留め、ファイルとは別に保管してください（スクリーンショットは撮れません）。移行が終わったら、ファイルとメモは削除・処分してください。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Button {
                            noted.toggle()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: noted ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .foregroundStyle(noted ? SkylarkColors.primary : Color.secondary)
                                Text("パスワードを書き留めました")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(noted ? .isSelected : [])
                    }
                    .padding(24)
                }

                Button {
                    onDone()
                } label: {
                    Text("閉じる")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(SkylarkColors.primary)
                .disabled(!noted)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .navigationTitle("パスワードを控えてください")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
    }
}

/// 復元時のパスワード入力用・保護付きシート。
/// 誤パスワード時は入力を保持したままインラインでエラー表示する。
public struct BackupPasswordInputSheet: View {
    private static let maxPasswordInput = 64

    public let wrongPassword: Bool
    public let isWorking: Bool
    public let disableScreenshotProtection: Bool
    public let onInputChanged: () -> Void
    public let onSubmit: (String) -> Void
    public let onCancel: () -> Void

    @State private var password = ""
    @FocusState private var isFocused: Bool

    public init(
        wrongPassword: Bool,
        isWorking: Bool,
        disableScreenshotProtection: Bool,
        onInputChanged: @escaping () -> Void,
        onSubmit: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.wrongPassword = wrongPassword
        self.isWorking = isWorking
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onInputChanged = onInputChanged
        self.onSubmit = onSubmit
        self.onCancel = onCancel
    }

    private var canSubmit: Bool {
        BackupPassword.isWellFormed(BackupPassword.normalize(password)) && !isWorking
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("バックアップを作成したときに表示されたパスワードを入力してください。ハイフンや空白、大文字・小文字は区別しません。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 6) {
                            TextField("XXXX-XXXX-XXXX-XXXX-XXXX", text: Binding(
                                get: { password },
                                set: { newValue in
                                    let clamped = String(newValue.prefix(Self.maxPasswordInput))
                                    if clamped != password {
                                        password = clamped
                                        onInputChanged()
                                    }
                                }
                            ))
                            .focused($isFocused)
                            .font(.body.monospaced())
                            .keyboardType(.asciiCapable)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .disabled(isWorking)
                            .submitLabel(.done)
                            .onSubmit {
                                if canSubmit {
                                    isFocused = false
                                    onSubmit(password)
                                }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(wrongPassword ? Color.red : Color.clear, lineWidth: 1)
                            )

                            if wrongPassword {
                                Text("パスワードが違うか、ファイルが壊れています")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }

                        if isWorking {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("処理しています…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(24)
                }
                .scrollDismissesKeyboard(.interactively)

                HStack(spacing: 12) {
                    Button {
                        isFocused = false
                        onCancel()
                    } label: {
                        Text("キャンセル")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isWorking)

                    Button {
                        isFocused = false
                        onSubmit(password)
                    } label: {
                        Text("復元")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SkylarkColors.primary)
                    .disabled(!canSubmit)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .navigationTitle("バックアップから復元")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        isFocused = false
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
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, !isWorking else { return }
                isFocused = true
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isWorking)
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
    }
}
