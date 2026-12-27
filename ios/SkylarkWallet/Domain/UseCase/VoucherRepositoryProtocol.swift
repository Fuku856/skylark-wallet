import Foundation

public protocol VoucherRepositoryProtocol: Sendable {
    func observeVouchers() -> AsyncStream<[Voucher]>
    func getVouchers() async -> [Voucher]
    func getVoucher(id: String) async -> Voucher?
    func findByCode(_ code9: String) async -> Voucher?
    func add(code9: String, memo: String) async throws -> Voucher
    func addAll(codes: [String], memo: String) async throws -> [Voucher]
    func saveResult(id: String, result: VoucherResult, html: String) async throws
    func markError(id: String, message: String) async throws
    func updateMemo(id: String, memo: String) async throws
    func getResultHtml(id: String) async -> String?
    func delete(id: String) async throws
    func observeUnreadableCount() -> AsyncStream<Int>
    func deleteUnreadable() async throws
    func exportBackup() async -> [VoucherBackup]
    func importBackup(_ entries: [VoucherBackup]) async throws -> ImportSummary
}
