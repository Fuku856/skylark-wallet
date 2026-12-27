@testable import SkylarkWallet
import XCTest

private final class DummyBarcodeRepository: VoucherRepositoryProtocol, @unchecked Sendable {
    var items: [Voucher] = []
    func observeVouchers() -> AsyncStream<[Voucher]> { AsyncStream { $0.yield(items); $0.finish() } }
    func getVouchers() async -> [Voucher] { items }
    func getVoucher(id: String) async -> Voucher? { items.first { $0.id == id } }
    func findByCode(_ code9: String) async -> Voucher? { items.first { $0.code9 == code9 } }
    func add(code9: String, memo: String) async throws -> Voucher { fatalError() }
    func addAll(codes: [String], memo: String) async throws -> [Voucher] { fatalError() }
    func saveResult(id: String, result: VoucherResult, html: String) async throws {}
    func markError(id: String, message: String) async throws {}
    func updateMemo(id: String, memo: String) async throws {}
    func getResultHtml(id: String) async -> String? { nil }
    func delete(id: String) async throws {}
    func observeUnreadableCount() -> AsyncStream<Int> { AsyncStream { $0.yield(0); $0.finish() } }
    func deleteUnreadable() async throws {}
    func exportBackup() async -> [VoucherBackup] { [] }
    func importBackup(_ entries: [VoucherBackup]) async throws -> ImportSummary {
        ImportSummary(added: 0, skippedDuplicate: 0, skippedInvalid: 0)
    }
}

@MainActor
final class BarcodeViewModelTests: XCTestCase {
    private let now: Int64 = 1_700_000_000_000

    func testKeepsOpenedOrderEvenAfterBalanceUpdate() {
        let v1 = Voucher(id: "1", code9: "ABC123XY1", barcode13: "6674577439187", balance: 500, expiryAt: now + 1000, createdAt: 1)
        let v2 = Voucher(id: "2", code9: "ABC123XY2", barcode13: "4901234567894", balance: 2000, expiryAt: now + 2000, createdAt: 2)
        let vm = BarcodeViewModel(
            initialVoucherId: nil,
            repository: DummyBarcodeRepository(),
            barcodeOrder: .balance,
            autoBrightness: true
        )

        vm.apply(all: [v1, v2], now: now)
        XCTAssertEqual(vm.vouchers.map(\.id), ["1", "2"])

        // 1 の残高が 2 より大きくなっても、開いた時点の順序を維持する
        let v1Updated = Voucher(id: "1", code9: "ABC123XY1", barcode13: "6674577439187", balance: 5000, expiryAt: now + 1000, createdAt: 1)
        vm.apply(all: [v1Updated, v2], now: now)
        XCTAssertEqual(vm.vouchers.map(\.id), ["1", "2"])
    }

    func testSingleVoucherModeReturnsOnlyTargetVoucher() {
        let v1 = Voucher(id: "1", code9: "ABC123XY1", barcode13: "6674577439187", balance: 500, expiryAt: now + 1000, createdAt: 1)
        let v2 = Voucher(id: "2", code9: "ABC123XY2", barcode13: "4901234567894", balance: 2000, expiryAt: now + 2000, createdAt: 2)
        let vm = BarcodeViewModel(
            initialVoucherId: "2",
            repository: DummyBarcodeRepository(),
            barcodeOrder: .expiry,
            autoBrightness: false
        )

        vm.apply(all: [v1, v2], now: now)
        XCTAssertEqual(vm.vouchers.map(\.id), ["2"])
        XCTAssertFalse(vm.autoBrightness)
    }
}
