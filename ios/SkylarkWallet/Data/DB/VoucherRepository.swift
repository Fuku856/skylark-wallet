import Foundation
import GRDB

public final class VoucherRepository: VoucherRepositoryProtocol, @unchecked Sendable {
    private let database: AppDatabase
    private let cipher: any StringCipher

    public init(database: AppDatabase, cipher: any StringCipher) {
        self.database = database
        self.cipher = cipher
    }

    public func observeVouchers() -> AsyncStream<[Voucher]> {
        AsyncStream { continuation in
            let observation = ValueObservation.tracking { db in
                try VoucherRecord.fetchAll(db)
            }
            let cancellable = observation.start(
                in: database.dbQueue,
                scheduling: .async(onQueue: .global(qos: .userInitiated)),
                onError: { error in
                    DebugLog.error("voucher", "observeVouchers error", error: error)
                },
                onChange: { [weak self] records in
                    guard let self else { return }
                    let vouchers = records.compactMap { self.toDomain($0) }
                    continuation.yield(vouchers)
                }
            )
            continuation.onTermination = { _ in
                cancellable.cancel()
            }
        }
    }

    public func observeUnreadableCount() -> AsyncStream<Int> {
        AsyncStream { continuation in
            let observation = ValueObservation.tracking { db in
                try VoucherRecord.fetchAll(db)
            }
            let cancellable = observation.start(
                in: database.dbQueue,
                scheduling: .async(onQueue: .global(qos: .userInitiated)),
                onError: { error in
                    DebugLog.error("voucher", "observeUnreadableCount error", error: error)
                },
                onChange: { [weak self] records in
                    guard let self else { return }
                    let count = records.filter { !self.isReadable($0) }.count
                    continuation.yield(count)
                }
            )
            continuation.onTermination = { _ in
                cancellable.cancel()
            }
        }
    }

    public func getVouchers() async -> [Voucher] {
        do {
            let records = try await database.dbQueue.read { db in
                try VoucherRecord.fetchAll(db)
            }
            return records.compactMap { toDomain($0) }
        } catch {
            DebugLog.error("voucher", "getVouchers failed", error: error)
            return []
        }
    }

    public func getVoucher(id: String) async -> Voucher? {
        do {
            let record = try await database.dbQueue.read { db in
                try VoucherRecord.fetchOne(db, key: id)
            }
            return record.flatMap { toDomain($0) }
        } catch {
            DebugLog.error("voucher", "getVoucher failed", error: error)
            return nil
        }
    }

    public func findByCode(_ code9: String) async -> Voucher? {
        await getVouchers().first { $0.code9 == code9 }
    }

    public func add(code9: String, memo: String) async throws -> Voucher {
        let id = UUID().uuidString.lowercased()
        let encryptedCode = try cipher.encrypt(code9, associatedData: id)
        let record = VoucherRecord(
            id: id,
            encryptedCode9: encryptedCode,
            memo: memo,
            createdAt: Voucher.currentTimeMillis()
        )
        try await database.dbQueue.write { db in
            try record.insert(db)
        }
        DebugLog.log("voucher", "add id=\(id)")
        guard let domain = toDomain(record) else {
            throw CipherError.invalidUtf8
        }
        return domain
    }

    public func addAll(codes: [String], memo: String) async throws -> [Voucher] {
        guard !codes.isEmpty else { return [] }
        let baseTime = Voucher.currentTimeMillis()
        var records: [VoucherRecord] = []
        records.reserveCapacity(codes.count)
        for (index, code9) in codes.enumerated() {
            let id = UUID().uuidString.lowercased()
            let encryptedCode = try cipher.encrypt(code9, associatedData: id)
            records.append(
                VoucherRecord(
                    id: id,
                    encryptedCode9: encryptedCode,
                    memo: memo,
                    createdAt: baseTime + Int64(index)
                )
            )
        }
        let recordsToInsert = records
        try await database.dbQueue.write { db in
            for record in recordsToInsert {
                try record.insert(db)
            }
        }
        DebugLog.log("voucher", "addAll count=\(recordsToInsert.count)")
        return recordsToInsert.compactMap { toDomain($0) }
    }

    public func saveResult(id: String, result: VoucherResult, html: String) async throws {
        let encBarcode = try cipher.encrypt(result.barcode13, associatedData: id)
        let encHtml = try cipher.encrypt(html, associatedData: id)
        let now = Voucher.currentTimeMillis()
        try await database.dbQueue.write { db in
            guard var current = try VoucherRecord.fetchOne(db, key: id) else { return }
            current.encryptedBarcode13 = encBarcode
            current.encryptedResultHtml = encHtml
            current.balance = result.balance
            current.expiryAt = result.expiryAt ?? current.expiryAt
            current.balanceCheckedAt = result.balanceCheckedAt
            current.lastUpdatedAt = now
            current.lastError = nil
            try current.update(db)
        }
        DebugLog.log("voucher", "saveResult id=\(id)")
    }

    public func markError(id: String, message: String) async throws {
        DebugLog.log("voucher", "markError id=\(id)")
        try await database.dbQueue.write { db in
            guard var current = try VoucherRecord.fetchOne(db, key: id) else { return }
            current.lastError = message
            try current.update(db)
        }
    }

    public func updateMemo(id: String, memo: String) async throws {
        let normalized = MemoNormalizer.normalize(memo)
        try await database.dbQueue.write { db in
            guard var current = try VoucherRecord.fetchOne(db, key: id) else { return }
            current.memo = normalized
            try current.update(db)
        }
    }

    public func getResultHtml(id: String) async -> String? {
        guard let record = try? await database.dbQueue.read({ db in
            try VoucherRecord.fetchOne(db, key: id)
        }) else { return nil }
        return record.encryptedResultHtml.flatMap { decryptOrNull($0, id: id) }
    }

    public func delete(id: String) async throws {
        DebugLog.log("voucher", "delete id=\(id)")
        try await database.dbQueue.write { db in
            _ = try VoucherRecord.deleteOne(db, key: id)
        }
    }

    public func deleteUnreadable() async throws {
        let records = try await database.dbQueue.read { db in
            try VoucherRecord.fetchAll(db)
        }
        let unreadableIds = records.filter { !isReadable($0) }.map(\.id)
        try await database.dbQueue.write { db in
            for id in unreadableIds {
                _ = try VoucherRecord.deleteOne(db, key: id)
            }
        }
        DebugLog.log("voucher", "deleteUnreadable count=\(unreadableIds.count)")
    }

    public func exportBackup() async -> [VoucherBackup] {
        guard let records = try? await database.dbQueue.read({ db in
            try VoucherRecord.fetchAll(db)
        }) else { return [] }
        return records.compactMap { record in
            guard let code9 = decryptOrNull(record.encryptedCode9, id: record.id) else {
                return nil
            }
            return VoucherBackup(
                code9: code9,
                barcode13: record.encryptedBarcode13.flatMap { decryptOrNull($0, id: record.id) },
                resultHtml: record.encryptedResultHtml.flatMap { decryptOrNull($0, id: record.id) },
                balance: record.balance,
                expiryAt: record.expiryAt,
                balanceCheckedAt: record.balanceCheckedAt,
                lastUpdatedAt: record.lastUpdatedAt,
                memo: record.memo,
                createdAt: record.createdAt
            )
        }
    }

    public func importBackup(_ entries: [VoucherBackup]) async throws -> ImportSummary {
        let cipher = self.cipher
        let summary = try await database.dbQueue.write { db -> ImportSummary in
            let existingRecords = try VoucherRecord.fetchAll(db)
            var known = Set(existingRecords.compactMap { record -> String? in
                try? cipher.decrypt(record.encryptedCode9, associatedData: record.id)
            })
            var duplicate = 0
            var invalid = 0
            var added = 0

            for entry in entries {
                if !CodeNormalizer.isValid(entry.code9) {
                    invalid += 1
                    continue
                }
                if !known.insert(entry.code9).inserted {
                    duplicate += 1
                    continue
                }
                let id = UUID().uuidString.lowercased()
                let encCode = try cipher.encrypt(entry.code9, associatedData: id)
                let encBarcode: String?
                if let bc = entry.barcode13, Ean13.isValid(bc) {
                    encBarcode = try cipher.encrypt(bc, associatedData: id)
                } else {
                    encBarcode = nil
                }
                let encHtml: String?
                if let html = entry.resultHtml {
                    encHtml = try cipher.encrypt(html, associatedData: id)
                } else {
                    encHtml = nil
                }
                let record = VoucherRecord(
                    id: id,
                    encryptedCode9: encCode,
                    encryptedBarcode13: encBarcode,
                    encryptedResultHtml: encHtml,
                    balance: entry.balance,
                    expiryAt: entry.expiryAt,
                    balanceCheckedAt: entry.balanceCheckedAt,
                    lastUpdatedAt: entry.lastUpdatedAt,
                    memo: MemoNormalizer.normalize(entry.memo),
                    createdAt: entry.createdAt
                )
                try record.insert(db)
                added += 1
            }
            return ImportSummary(added: added, skippedDuplicate: duplicate, skippedInvalid: invalid)
        }
        DebugLog.log("voucher", "import added=\(summary.added) duplicate=\(summary.skippedDuplicate) invalid=\(summary.skippedInvalid)")
        return summary
    }

    private func isReadable(_ record: VoucherRecord) -> Bool {
        decryptOrNull(record.encryptedCode9, id: record.id) != nil
    }

    private func toDomain(_ record: VoucherRecord) -> Voucher? {
        guard let code9 = decryptOrNull(record.encryptedCode9, id: record.id) else {
            return nil
        }
        return Voucher(
            id: record.id,
            code9: code9,
            barcode13: record.encryptedBarcode13.flatMap { decryptOrNull($0, id: record.id) },
            balance: record.balance,
            expiryAt: record.expiryAt,
            balanceCheckedAt: record.balanceCheckedAt,
            lastUpdatedAt: record.lastUpdatedAt,
            memo: record.memo,
            createdAt: record.createdAt,
            hasResultHtml: record.encryptedResultHtml != nil,
            lastError: record.lastError
        )
    }

    private func decryptOrNull(_ cipherText: String, id: String) -> String? {
        do {
            return try cipher.decrypt(cipherText, associatedData: id)
        } catch {
            DebugLog.log("voucher", "decrypt failed \(DebugLog.causeChain(error))")
            return nil
        }
    }
}
