import SwiftUI

/// 照会中に画面全体へ重ねる、サイトの入力画面（WKWebView）。
public struct LookupOverlayView: View {
    public let state: RefreshViewModel.ActiveState
    public let termsAgreed: Bool
    public let callbacks: LookupPageCallbacks
    public let onSkip: () -> Void
    public let onCancel: () -> Void

    public init(
        state: RefreshViewModel.ActiveState,
        termsAgreed: Bool,
        callbacks: LookupPageCallbacks,
        onSkip: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.state = state
        self.termsAgreed = termsAgreed
        self.callbacks = callbacks
        self.onSkip = onSkip
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBanner
                ZStack {
                    LookupWebView(
                        code9: state.target.code9,
                        agree: termsAgreed,
                        loadKey: state.loadKey,
                        callbacks: callbacks
                    )
                    if state.phase != .awaitingCheck {
                        Color(.systemBackground)
                            .opacity(0.92)
                            .ignoresSafeArea()
                            .overlay {
                                ProgressView()
                                    .controlSize(.large)
                            }
                            .allowsHitTesting(true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("中止")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("残高を照会")
                            .font(.subheadline.weight(.semibold))
                        Text("\(state.target.memo.isEmpty ? "優待券" : state.target.memo)（末尾 \(state.target.last3)）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                if let progress = state.progress {
                    ToolbarItem(placement: .confirmationAction) {
                        HStack(spacing: 8) {
                            Text("\(progress.current) / \(progress.total)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.tint)
                            let canSkip = state.phase != .saving && state.phase != .waitingNext
                            Button(action: onSkip) {
                                Text("スキップ")
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                            }
                            .disabled(!canSkip)
                        }
                    }
                }
            }
        }
    }

    private var statusBanner: some View {
        let awaiting = state.phase == .awaitingCheck
        return VStack(alignment: .leading, spacing: 4) {
            if state.retrying {
                let text = [
                    "認証を確認できませんでした。もう一度チェックしてください。",
                    state.retryMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
                ]
                .compactMap { $0?.isEmpty == false ? $0 : nil }
                .joined(separator: "\n")
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Text(statusText)
                .font(.footnote)
                .foregroundStyle(awaiting ? Color.primary : Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(awaiting ? Color.accentColor.opacity(0.16) : Color(.secondarySystemBackground))
    }

    private var statusText: String {
        switch state.phase {
        case .loadingPage:
            return "公式サイトの入力画面を開いています…"
        case .awaitingCheck:
            return "「私はロボットではありません」にチェックを付けてください。ご優待番号と規約への同意は入力済みで、チェックが済むと自動で送信します。"
        case .submitting:
            return "送信しています…"
        case .saving:
            return "結果を保存しています…"
        case .waitingNext:
            return "サイトへの連続アクセスを避けるため、少し待っています…"
        }
    }
}
