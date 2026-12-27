import SwiftUI

/// バーコード表示画面（Phase 2 基本版。Phase 3 で横スワイプページャー・自動最大輝度・公式画面表示を追加）。
public struct BarcodeBasicView: View {
    let initialVoucherId: String?
    let repository: any VoucherRepositoryProtocol
    let order: BarcodeOrder
    let disableScreenshotProtection: Bool

    @State private var vouchers: [Voucher] = []
    @State private var loading = true

    public var body: some View {
        Group {
            if loading {
                ProgressView()
            } else if vouchers.isEmpty {
                Text("表示できるバーコードがありません。\n優待券を照会するとバーコードを取得できます。")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(32)
            } else {
                ScrollView {
                    VStack(spacing: 20) {
                        ForEach(vouchers) { voucher in
                            VStack(spacing: 12) {
                                Text(voucher.memo.isEmpty ? "優待券" : voucher.memo)
                                    .font(.title3.weight(.semibold))
                                Text("末尾 \(voucher.last3)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if let balance = voucher.balance {
                                    Text("\(Format.yen(balance))円")
                                        .font(.largeTitle.weight(.bold).monospacedDigit())
                                }
                                if let bc = voucher.barcode13 {
                                    Ean13BarcodeView(code: bc)
                                }
                                if let expiry = voucher.expiryAt {
                                    Text("有効期限 \(Format.dateTime(expiry))")
                                        .font(.subheadline)
                                }
                                if let checkedAt = voucher.balanceCheckedAt {
                                    Text("\(Format.dateTime(checkedAt)) 時点の残高")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 28, style: .continuous)
                                    .fill(SkylarkColors.cardBackground)
                            )
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SkylarkColors.pageBackground)
        .navigationTitle("バーコード")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let all = await repository.getVouchers()
            let now = Voucher.currentTimeMillis()
            vouchers = VoucherSections.of(all).barcodeList(initialId: initialVoucherId, now: now, order: order)
            loading = false
        }
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
    }
}
