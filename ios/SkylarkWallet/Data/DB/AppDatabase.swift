import Foundation
import GRDB

/// GRDB (SQLite) データベースの初期化とマイグレーション。
/// DB ファイルには iCloud バックアップ除外属性を付与する。
public final class AppDatabase: Sendable {
    public let dbQueue: DatabaseQueue

    public init(dbQueue: DatabaseQueue) throws {
        self.dbQueue = dbQueue
        try Self.migrator.migrate(dbQueue)
    }

    public static func openDefault() throws -> AppDatabase {
        let fm = FileManager.default
        let appSupport = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dbDir = appSupport.appendingPathComponent("SkylarkWallet", isDirectory: true)
        if !fm.fileExists(atPath: dbDir.path) {
            try fm.createDirectory(at: dbDir, withIntermediateDirectories: true)
        }
        try excludeFromBackup(url: dbDir)
        try? fm.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: dbDir.path
        )

        let dbURL = dbDir.appendingPathComponent("skylark_wallet.sqlite")
        let queue = try DatabaseQueue(path: dbURL.path)
        try? excludeFromBackup(url: dbURL)
        try? fm.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: dbURL.path
        )
        return try AppDatabase(dbQueue: queue)
    }

    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(dbQueue: DatabaseQueue())
    }

    private static func excludeFromBackup(url: URL) throws {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_create_vouchers") { db in
            try db.create(table: VoucherRecord.databaseTableName) { t in
                t.primaryKey("id", .text).notNull()
                t.column("encryptedCode9", .text).notNull()
                t.column("encryptedBarcode13", .text)
                t.column("encryptedResultHtml", .text)
                t.column("balance", .integer)
                t.column("expiryAt", .integer)
                t.column("balanceCheckedAt", .integer)
                t.column("lastUpdatedAt", .integer)
                t.column("memo", .text).notNull().defaults(to: "")
                t.column("createdAt", .integer).notNull()
                t.column("lastError", .text)
            }
        }
        return migrator
    }
}
