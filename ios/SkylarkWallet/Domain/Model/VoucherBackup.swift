import Foundation

/// 端末移行用に書き出す、復号済みの券。ID は移行先で振り直す。
public struct VoucherBackup: Equatable, Sendable {
    public let code9: String
    public let barcode13: String?
    public let resultHtml: String?
    public let balance: Int?
    public let expiryAt: Int64?
    public let balanceCheckedAt: Int64?
    public let lastUpdatedAt: Int64?
    public let memo: String
    public let createdAt: Int64

    public init(
        code9: String,
        barcode13: String? = nil,
        resultHtml: String? = nil,
        balance: Int? = nil,
        expiryAt: Int64? = nil,
        balanceCheckedAt: Int64? = nil,
        lastUpdatedAt: Int64? = nil,
        memo: String = "",
        createdAt: Int64
    ) {
        self.code9 = code9
        self.barcode13 = barcode13
        self.resultHtml = resultHtml
        self.balance = balance
        self.expiryAt = expiryAt
        self.balanceCheckedAt = balanceCheckedAt
        self.lastUpdatedAt = lastUpdatedAt
        self.memo = memo
        self.createdAt = createdAt
    }
}

/// バックアップから読み込んだ結果。
public struct ImportSummary: Equatable, Sendable {
    public let added: Int
    /// 同じ9桁が登録済み（またはファイル内で重複）のため飛ばした数。
    public let skippedDuplicate: Int
    /// 9桁の形式が正しくないため飛ばした数。
    public let skippedInvalid: Int

    public init(added: Int, skippedDuplicate: Int, skippedInvalid: Int) {
        self.added = added
        self.skippedDuplicate = skippedDuplicate
        self.skippedInvalid = skippedInvalid
    }
}
