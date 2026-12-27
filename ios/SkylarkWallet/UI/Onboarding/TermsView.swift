import SwiftUI

public let skylarkTermsUrl = "https://www.skylarkyutaiken.com/input#riyoukiyaku"

/// サイトの利用規約への同意画面（Android 版 TermsScreen.kt 準拠）。
public struct TermsView: View {
    public let alreadyAgreed: Bool
    public let onOpenTerms: () -> Void
    public let onAgree: () -> Void
    public let onDecline: () -> Void

    @State private var checked: Bool

    public init(
        alreadyAgreed: Bool,
        onOpenTerms: @escaping () -> Void,
        onAgree: @escaping () -> Void,
        onDecline: @escaping () -> Void
    ) {
        self.alreadyAgreed = alreadyAgreed
        self.onOpenTerms = onOpenTerms
        self.onAgree = onAgree
        self.onDecline = onDecline
        self._checked = State(initialValue: alreadyAgreed)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("ご利用の前に")
                    .font(.largeTitle.weight(.bold))
                    .padding(.top, 16)

                Text("このアプリは、すかいらーく優待券サービスサイトに代わってご優待番号と画像の番号を送信し、残高・有効期限・バーコードを取得します。\n\nサイトの照会には「すかいらーくご優待券ご利用規約」への同意が必要です。内容をご確認のうえ、同意してください。")
                    .font(.body)

                Text("ご優待番号・バーコード番号・照会結果は端末内で暗号化して保存し、外部のサーバーには送りません。サイトへのアクセスは、照会の操作をしたときだけ行います。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button(action: onOpenTerms) {
                    Label("利用規約を開く", systemImage: "doc.text")
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(SkylarkColors.primary)

                Button {
                    checked.toggle()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: checked ? "checkmark.square.fill" : "square")
                            .font(.title3)
                            .foregroundStyle(checked ? SkylarkColors.primary : .secondary)
                        Text("利用規約に同意する")
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 24)

                Button(action: onAgree) {
                    Text("同意して続ける")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(SkylarkColors.primary)
                .disabled(!checked)

                Button(action: onDecline) {
                    Text(alreadyAgreed ? "同意を取り消す" : "同意せずに続ける（照会はできません）")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(SkylarkColors.primary)
            }
            .padding(24)
        }
        .background(SkylarkColors.pageBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}
