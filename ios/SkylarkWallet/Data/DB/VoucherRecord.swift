import Foundation
import GRDB

/// 優待券の保存形式。9桁・13桁・結果 HTML は暗号文（Base64）のみを保存する。
/// Android 版 VoucherEntity と同一カラム構造。
public struct VoucherRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
    public static let databaseTableName = "vouchers"

    public var id: String
    public var encryptedCode9: String
    public var encryptedBarcode13: String?
    public var encryptedResultHtml: String?
    public var balance: Int?
    public var expiryAt: Int64?
    public var balanceCheckedAt: Int64?
    public var lastUpdatedAt: Int64?
    public var memo: String
    public var createdAt: Int64
    public var lastError: String?

    public init(
        id: String,
        encryptedCode9: String,
        encryptedBarcode13: String? = nil,
        encryptedResultHtml: String? = nil,
        balance: Int? = nil,
        expiryAt: Int64? = nil,
        balanceCheckedAt: Int64? = nil,
        lastUpdatedAt: Int64? = nil,
        memo: String = "",
        createdAt: Int64,
        lastError: String? = nil
    ) {
        self.id = id
        self.encryptedCode9 = encryptedCode9
        self.encryptedBarcode13 = encryptedBarcode13
        self.encryptedResultHtml = encryptedResultHtml
        self.balance = balance
        self.expiryAt = expiryAt
        self.balanceCheckedAt = balanceCheckedAt
        self.lastUpdatedAt = lastUpdatedAt
        self.memo = memo
        self.createdAt = createdAt
        self.lastError = lastError
    }
}
