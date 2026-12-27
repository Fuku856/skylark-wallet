@testable import SkylarkWallet
import XCTest

private final class StubVoucherRepository: VoucherRepositoryProtocol, @unchecked Sendable {
    var items: [Voucher] = []
    var shouldFailAddAll = false

    func observeVouchers() -> AsyncStream<[Voucher]> { AsyncStream { $0.yield(items); $0.finish() } }
    func getVouchers() async -> [Voucher] { items }
    func getVoucher(id: String) async -> Voucher? { items.first { $0.id == id } }
    func findByCode(_ code9: String) async -> Voucher? { items.first { $0.code9 == code9 } }
    func add(code9: String, memo: String) async throws -> Voucher {
        let v = Voucher(id: UUID().uuidString, code9: code9, memo: memo, createdAt: 1)
        items.append(v)
        return v
    }
    func addAll(codes: [String], memo: String) async throws -> [Voucher] {
        if shouldFailAddAll { throw NSError(domain: "Test", code: 1) }
        var added: [Voucher] = []
        for c in codes {
            let v = Voucher(id: UUID().uuidString, code9: c, memo: memo, createdAt: 1)
            items.append(v)
            added.append(v)
        }
        return added
    }
    func saveResult(id: String, result: VoucherResult, html: String) async throws {}
    func markError(id: String, message: String) async throws {}
    func updateMemo(id: String, memo: String) async throws {}
    func getResultHtml(id: String) async -> String? { nil }
    func delete(id: String) async throws { items.removeAll { $0.id == id } }
    func observeUnreadableCount() -> AsyncStream<Int> { AsyncStream { $0.yield(0); $0.finish() } }
    func deleteUnreadable() async throws {}
    func exportBackup() async -> [VoucherBackup] { [] }
    func importBackup(_ entries: [VoucherBackup]) async throws -> ImportSummary {
        ImportSummary(added: 0, skippedDuplicate: 0, skippedInvalid: 0)
    }
}

@MainActor
final class BatchImportViewModelTests: XCTestCase {
    func testOpenFiltersDuplicatesAndEnforcesMaxBatch() async {
        let repo = StubVoucherRepository()
        repo.items = [Voucher(id: "existing", code9: "000000000", createdAt: 1)]
        let vm = BatchImportViewModel(registerVouchers: RegisterVouchersUseCase(repository: repo))

        let lines = (0...104).map { String(format: "%09d", $0) }.joined(separator: "\n")
        let preview = await vm.open(rawText: lines, memo: "テスト")

        XCTAssertEqual(preview.duplicateCount, 1)
        XCTAssertEqual(preview.candidates.count, BatchImportViewModel.maxBatch)
        XCTAssertEqual(preview.omittedCount, 4)
        XCTAssertEqual(vm.preview?.memo, "テスト")
    }

    func testRegisterSuccessAndFailureHandling() async {
        let repo = StubVoucherRepository()
        let vm = BatchImportViewModel(registerVouchers: RegisterVouchersUseCase(repository: repo))

        let opened = await vm.open(rawText: "ABC-123-XYZ\nDEF-456-UVW", memo: "家族")
        XCTAssertEqual(opened.candidates.count, 2)

        repo.shouldFailAddAll = true
        vm.register(startRefresh: true)
        guard await waitUntil(description: "batch register failure state", {
            vm.preview?.failed == true && vm.preview?.registering == false
        }) else { return }
        XCTAssertEqual(vm.preview?.failed, true)
        XCTAssertEqual(vm.preview?.registering, false)
        XCTAssertEqual(vm.preview?.selected.count, 2)

        repo.shouldFailAddAll = false
        vm.select(["ABC123XYZ"])
        vm.register(startRefresh: false)
        guard await waitUntil(description: "batch register completion", {
            vm.preview == nil && !vm.registeredEvents.isEmpty
        }) else { return }
        XCTAssertNil(vm.preview)
        let event = vm.consumeRegisteredEvent()
        XCTAssertEqual(event?.voucherIds.count, 1)
        XCTAssertEqual(event?.startRefresh, false)
    }
}
