import Foundation

/// ホームの区分（未使用・使用済み）と並び順。バーコード画面もこれに合わせて券を並べる。
public struct VoucherSections: Equatable, Sendable {
    /// 未使用の券（期限の近い順）。
    public let active: [Voucher]
    /// 残高0円の券（新しく登録したものほど前）。
    public let used: [Voucher]

    public init(active: [Voucher], used: [Voucher]) {
        self.active = active
        self.used = used
    }

    /// バーコード画面で並べる券。
    /// initialId があればその券1枚のみ（バーコード13桁がある場合）を返す。
    /// 無ければ未使用かつ期限内の券を order の順で返す（期限切れの券は出さない）。
    public func barcodeList(
        initialId: String?,
        now: Int64,
        order: BarcodeOrder = .expiry
    ) -> [Voucher] {
        if let initialId {
            return (active + used).filter { $0.id == initialId && $0.barcode13 != nil }
        }
        return active
            .filter { $0.barcode13 != nil && !$0.isExpired(now: now) }
            .sorted { lhs, rhs in
                switch order {
                case .expiry: return Voucher.expiryOrder(lhs, rhs)
                case .balance: return Voucher.balanceOrder(lhs, rhs)
                }
            }
    }

    /// vouchers を ids の順に並べ直す。ids に無い券は元の順のまま後ろに付ける。
    public static func keepOrder(_ vouchers: [Voucher], ids: [String]) -> [Voucher] {
        var positions: [String: Int] = [:]
        for (index, id) in ids.enumerated() {
            positions[id] = index
        }
        return vouchers.enumerated().sorted { lhs, rhs in
            let lp = positions[lhs.element.id] ?? Int.max
            let rp = positions[rhs.element.id] ?? Int.max
            if lp != rp { return lp < rp }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func of(_ vouchers: [Voucher]) -> VoucherSections {
        VoucherSections(
            active: vouchers.filter { !$0.isUsed }.sorted(by: Voucher.expiryOrder),
            used: vouchers.filter(\.isUsed).sorted { $0.createdAt > $1.createdAt }
        )
    }
}
