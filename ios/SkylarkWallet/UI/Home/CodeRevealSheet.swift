import SwiftUI

/// 本人確認後に 9 桁のご優待番号を表示するシート。
/// 画面保護を直接適用し、アプリを離れたら自動で閉じる。
public struct CodeRevealSheet: View {
    @Environment(\.scenePhase) private var scenePhase
    public let voucher: Voucher
    public let disableScreenshotProtection: Bool
    public let onDismiss: () -> Void

    public init(
        voucher: Voucher,
        disableScreenshotProtection: Bool,
        onDismiss: @escaping () -> Void
    ) {
        self.voucher = voucher
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onDismiss = onDismiss
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(voucher.memo.isEmpty ? "優待券" : voucher.memo)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(Format.code(voucher.code9))
                    .font(.title.monospaced().weight(.bold))
                    .padding(.vertical, 20)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                Spacer()
            }
            .padding(24)
            .navigationTitle("ご優待番号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる", action: onDismiss)
                }
            }
        }
        .presentationDetents([.height(260)])
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                onDismiss()
            }
        }
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
    }
}
