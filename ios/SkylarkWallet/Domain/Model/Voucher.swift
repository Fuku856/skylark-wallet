import Foundation

/// 復号済みの優待券。日時は Android 版と互換の Epoch Millis (Int64)。
public struct Voucher: Identifiable, Equatable, Sendable {
    public let id: String
    public let code9: String
    public let barcode13: String?
    public let balance: Int?
    public let expiryAt: Int64?
    public let balanceCheckedAt: Int64?
    public let lastUpdatedAt: Int64?
    public let memo: String
    public let createdAt: Int64
    public let hasResultHtml: Bool
    public let lastError: String?

    public init(
        id: String,
        code9: String,
        barcode13: String? = nil,
        balance: Int? = nil,
        expiryAt: Int64? = nil,
        balanceCheckedAt: Int64? = nil,
        lastUpdatedAt: Int64? = nil,
        memo: String = "",
        createdAt: Int64,
        hasResultHtml: Bool = false,
        lastError: String? = nil
    ) {
        self.id = id
        self.code9 = code9
        self.barcode13 = barcode13
        self.balance = balance
        self.expiryAt = expiryAt
        self.balanceCheckedAt = balanceCheckedAt
        self.lastUpdatedAt = lastUpdatedAt
        self.memo = memo
        self.createdAt = createdAt
        self.hasResultHtml = hasResultHtml
        self.lastError = lastError
    }

    public var last3: String { String(code9.suffix(3)) }

    /// 一度でも照会に成功しているか。
    public var isChecked: Bool { balance != nil }

    public var isUsed: Bool { balance == 0 }

    public func isExpired(now: Int64) -> Bool {
        guard let expiryAt else { return false }
        return expiryAt < now
    }

    /// 有効期限までの残り日数（切り上げ）。期限不明なら nil。
    public func daysUntilExpiry(now: Int64) -> Int64? {
        expiryAt.map { Self.daysUntil(expiryAt: $0, now: now) }
    }

    public func isExpiringSoon(now: Int64) -> Bool {
        guard let days = daysUntilExpiry(now: now) else { return false }
        return (0...Self.expiringSoonDays).contains(days)
    }

    /// 最終確認から日数が経っていて、再照会をすすめたい券か。
    public func needsRefresh(now: Int64) -> Bool {
        if !isChecked || isUsed { return false }
        guard let updated = lastUpdatedAt else { return true }
        return now - updated >= Self.staleDays * Self.dayMillis
    }

    /// 一括更新の対象（未使用かつ期限切れでない）。
    public func isRefreshTarget(now: Int64) -> Bool {
        !isUsed && !isExpired(now: now)
    }

    /// 合計残高に含める券（残高確認済み・未使用・期限内）。
    public func countsToTotal(now: Int64) -> Bool {
        guard let balance else { return false }
        return balance > 0 && !isExpired(now: now)
    }

    public static let dayMillis: Int64 = 24 * 60 * 60 * 1000
    public static let expiringSoonDays: Int64 = 30
    public static let staleDays: Int64 = 7

    /// 現在時刻（Epoch Millis）。
    public static func currentTimeMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000.0).rounded(.towardZero))
    }

    /// expiryAt までの残り日数（切り上げ）。期限切れなら -1。復号せずに使えるよう期限だけを受け取る。
    public static func daysUntil(expiryAt: Int64, now: Int64) -> Int64 {
        let diff = expiryAt - now
        return diff < 0 ? -1 : (diff + dayMillis - 1) / dayMillis
    }

    /// 期限の近い順（期限不明は最後、同じなら登録順）。
    public static func expiryOrder(_ lhs: Voucher, _ rhs: Voucher) -> Bool {
        switch (lhs.expiryAt, rhs.expiryAt) {
        case let (l?, r?):
            if l != r { return l < r }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }
        return lhs.createdAt < rhs.createdAt
    }

    /// 残高の少ない順（残高不明は最後、同じなら期限の近い順）。
    public static func balanceOrder(_ lhs: Voucher, _ rhs: Voucher) -> Bool {
        switch (lhs.balance, rhs.balance) {
        case let (l?, r?):
            if l != r { return l < r }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }
        return expiryOrder(lhs, rhs)
    }
}
