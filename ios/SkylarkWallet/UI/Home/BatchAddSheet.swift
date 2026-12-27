import SwiftUI

/// 共有・複数貼り付けから抽出したご優待番号を確認し、一括登録するシート（Android 版 BatchAddSheet.kt 準拠）。
/// 全桁番号を並べるため、直接 `.secureScreen` で保護する。
public struct BatchAddSheet: View {
    public let preview: BatchImportViewModel.Preview
    public let disableScreenshotProtection: Bool
    public let onSelectionChange: (Set<String>) -> Void
    public let onMemoChange: (String) -> Void
    public let onDismiss: () -> Void
    public let onRegister: (Bool) -> Void

    @FocusState private var memoFocused: Bool

    public init(
        preview: BatchImportViewModel.Preview,
        disableScreenshotProtection: Bool,
        onSelectionChange: @escaping (Set<String>) -> Void,
        onMemoChange: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void,
        onRegister: @escaping (Bool) -> Void
    ) {
        self.preview = preview
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onSelectionChange = onSelectionChange
        self.onMemoChange = onMemoChange
        self.onDismiss = onDismiss
        self.onRegister = onRegister
    }

    private var allSelected: Bool {
        preview.selected.count == preview.candidates.count && !preview.candidates.isEmpty
    }

    private var canSubmit: Bool {
        !preview.selected.isEmpty && !preview.registering
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("抽出されたご優待番号を確認してください。不要な番号はチェックを外せます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if preview.duplicateCount > 0 {
                        Text("登録済みの \(preview.duplicateCount) 件は除外しました")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if preview.omittedCount > 0 {
                        Text("一度に登録できるのは \(preview.candidates.count) 件までです。残りの \(preview.omittedCount) 件は、登録後にもう一度共有または貼り付けてください")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Text("\(preview.selected.count) / \(preview.candidates.count) 件を選択中")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button {
                            onSelectionChange(allSelected ? [] : Set(preview.candidates))
                        } label: {
                            Text(allSelected ? "すべて解除" : "すべて選択")
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .padding(.trailing, -10)
                        .disabled(preview.registering)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                List(preview.candidates, id: \.self) { code in
                    let checked = preview.selected.contains(code)
                    Button {
                        guard !preview.registering else { return }
                        var next = preview.selected
                        if checked { next.remove(code) } else { next.insert(code) }
                        onSelectionChange(next)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(checked ? SkylarkColors.primary : .secondary)
                            Text(Format.code(code))
                                .font(.headline.monospaced())
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(preview.registering)
                    .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
                }
                .listStyle(.plain)

                VStack(alignment: .leading, spacing: 10) {
                    TextField("共通メモ（任意）", text: Binding(
                        get: { preview.memo },
                        set: onMemoChange
                    ))
                    .focused($memoFocused)
                    .disabled(preview.registering)
                    .submitLabel(.done)
                    .onSubmit { memoFocused = false }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))

                    if preview.failed {
                        Text("登録できませんでした。選択した内容は残っているので、もう一度お試しください")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    HStack(spacing: 8) {
                        Button {
                            memoFocused = false
                            onDismiss()
                        } label: {
                            Text("キャンセル")
                                .lineLimit(1)
                                .padding(.leading, 10)
                                .padding(.trailing, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .padding(.leading, -10)
                        .disabled(preview.registering)
                        Spacer()
                        Button("登録のみ") {
                            memoFocused = false
                            onRegister(false)
                        }
                        .skylarkGlassButton()
                        .disabled(!canSubmit)
                        Button("\(preview.selected.count)枚を登録して照会") {
                            memoFocused = false
                            onRegister(true)
                        }
                        .skylarkGlassButton(prominent: true)
                        .tint(SkylarkColors.primary)
                        .disabled(!canSubmit)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .navigationTitle("ご優待番号をまとめて登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        memoFocused = false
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
        }
        .presentationBackground(.ultraThinMaterial)
        .interactiveDismissDisabled(preview.registering)
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
    }
}
