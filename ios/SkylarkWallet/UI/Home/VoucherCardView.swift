import SwiftUI

/// ホーム一覧の優待券カード（iOS 標準メニュー＆コンテキストメニュー対応）。
public struct VoucherCardView: View {
    public let voucher: Voucher
    public let now: Int64
    public let revealed: Bool
    public let onRefresh: () -> Void
    public let onShowBarcode: () -> Void
    public let onEditMemo: () -> Void
    public let onDelete: () -> Void
    public let onRevealCode: () -> Void

    @State private var expanded = false

    public init(
        voucher: Voucher,
        now: Int64,
        revealed: Bool,
        onRefresh: @escaping () -> Void,
        onShowBarcode: @escaping () -> Void,
        onEditMemo: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onRevealCode: @escaping () -> Void
    ) {
        self.voucher = voucher
        self.now = now
        self.revealed = revealed
        self.onRefresh = onRefresh
        self.onShowBarcode = onShowBarcode
        self.onEditMemo = onEditMemo
        self.onDelete = onDelete
        self.onRevealCode = onRevealCode
    }

    private var detailsVisible: Bool {
        expanded || !voucher.isChecked
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(voucher.memo.isEmpty ? "優待券" : voucher.memo)
                        .font(.headline)
                        .lineLimit(1)
                    Text("末尾 \(voucher.last3)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    if let balance = voucher.balance {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            RollingYenView(
                                amount: revealed ? balance : 0,
                                font: .title2.weight(.semibold)
                            )
                            Text("円")
                                .font(.headline)
                        }
                    } else {
                        Text("残高未確認")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SkylarkColors.primary)
                    }
                    Text(
                        voucher.lastUpdatedAt.map { "最終確認 \(Format.dateTime($0))" }
                            ?? "タップして残高を照会"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                // iOS 標準のアクションメニュー（編集・削除・番号表示など）
                Menu {
                    cardMenuItems
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -8)
                .padding(.trailing, -8)
                .padding(.leading, -4)
                .accessibilityLabel("操作メニュー")
            }

            badgeRow

            if let expiry = voucher.expiryAt {
                Text("有効期限 \(Format.dateTime(expiry))")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }

            if detailsVisible {
                VStack(alignment: .leading, spacing: 10) {
                    if let err = voucher.lastError, !err.isEmpty {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    HStack(spacing: 10) {
                        Button(action: onRefresh) {
                            Label("更新", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.medium))
                                .padding(.vertical, 3)
                                .padding(.horizontal, 2)
                        }
                        .skylarkGlassButton()
                        .tint(SkylarkColors.primary)

                        if voucher.barcode13 != nil {
                            Button(action: onShowBarcode) {
                                Label("バーコード", systemImage: "barcode")
                                    .font(.subheadline.weight(.medium))
                                    .padding(.vertical, 3)
                                    .padding(.horizontal, 2)
                            }
                            .skylarkGlassButton(prominent: true)
                            .tint(SkylarkColors.primary)
                        }

                        Spacer()
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(SkylarkColors.cardBackground)
                .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
        )
        .saturation(voucher.isUsed ? 0.15 : 1.0)
        .opacity(voucher.isUsed ? 0.8 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture {
            if !voucher.isChecked {
                onRefresh()
            } else {
                withAnimation(.snappy(duration: 0.25)) {
                    expanded.toggle()
                }
            }
        }
        .contextMenu {
            cardMenuItems
        }
    }

    @ViewBuilder
    private var cardMenuItems: some View {
        Button(action: onRefresh) {
            Label("残高を更新", systemImage: "arrow.clockwise")
        }
        if voucher.barcode13 != nil {
            Button(action: onShowBarcode) {
                Label("バーコードを表示", systemImage: "barcode")
            }
        }
        Button(action: onRevealCode) {
            Label("ご優待番号を表示", systemImage: "eye")
        }
        Button(action: onEditMemo) {
            Label("メモを編集", systemImage: "pencil")
        }
        Divider()
        Button(role: .destructive, action: onDelete) {
            Label("削除", systemImage: "trash")
        }
    }

    @ViewBuilder
    private var badgeRow: some View {
        let days = voucher.daysUntilExpiry(now: now)
        let expiryLabel: String? = {
            if voucher.isExpired(now: now) { return "期限切れ" }
            if !voucher.isUsed && voucher.isExpiringSoon(now: now), let days { return "あと\(days)日" }
            return nil
        }()
        let stale = voucher.needsRefresh(now: now)
        let hasError = voucher.lastError != nil
        let used = voucher.isUsed

        if expiryLabel != nil || stale || hasError || used {
            HStack(spacing: 6) {
                if let expiryLabel {
                    pill(expiryLabel, bg: SkylarkColors.errorContainer, fg: SkylarkColors.onErrorContainer)
                }
                if stale {
                    pill("要更新", bg: SkylarkColors.tertiaryContainer, fg: SkylarkColors.onTertiaryContainer)
                }
                if hasError {
                    pill("エラー", bg: Color.red, fg: Color.white)
                }
                if used {
                    pill("使用済み", bg: Color(.tertiarySystemFill), fg: Color(.secondaryLabel))
                }
            }
        }
    }

    private func pill(_ text: String, bg: Color, fg: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(bg))
    }
}
