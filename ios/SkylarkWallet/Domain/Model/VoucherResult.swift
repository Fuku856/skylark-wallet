import Foundation

/// 結果画面から読み取った値。
public struct VoucherResult: Equatable, Sendable {
    public let balance: Int
    public let barcode13: String
    public let expiryAt: Int64?
    public let balanceCheckedAt: Int64?

    public init(balance: Int, barcode13: String, expiryAt: Int64?, balanceCheckedAt: Int64?) {
        self.balance = balance
        self.barcode13 = barcode13
        self.expiryAt = expiryAt
        self.balanceCheckedAt = balanceCheckedAt
    }
}
