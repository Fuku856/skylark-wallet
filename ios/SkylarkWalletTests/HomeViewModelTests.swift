@testable import SkylarkWallet
import XCTest

final class HomeViewModelTests: XCTestCase {
    private let now: Int64 = 1_700_000_000_000

    func testMakeAggregatesTotalExpiringSoonAndBarcodeAvailability() {
        let soon = Voucher(
            id: "1",
            code9: "ABC123XY1",
            barcode13: "6674577439187",
            balance: 1000,
            expiryAt: now + 5 * Voucher.dayMillis,
            lastUpdatedAt: 100,
            createdAt: 1
        )
        let later = Voucher(
            id: "2",
            code9: "ABC123XY2",
            barcode13: nil,
            balance: 2500,
            expiryAt: now + 60 * Voucher.dayMillis,
            lastUpdatedAt: 200,
            createdAt: 2
        )
        let used = Voucher(
            id: "3",
            code9: "ABC123XY3",
            barcode13: "4901234567894",
            balance: 0,
            expiryAt: now + 10 * Voucher.dayMillis,
            lastUpdatedAt: 300,
            createdAt: 3
        )
        let expired = Voucher(
            id: "4",
            code9: "ABC123XY4",
            barcode13: "4901234567894",
            balance: 500,
            expiryAt: now - 1,
            lastUpdatedAt: 50,
            createdAt: 4
        )

        let state = HomeUiState.make(vouchers: [soon, later, used, expired], unreadable: 2, now: now)
        XCTAssertFalse(state.loading)
        XCTAssertEqual(state.total, 3500)
        XCTAssertEqual(state.expiringSoonTotal, 1000)
        XCTAssertEqual(state.expiringSoonCount, 1)
        XCTAssertEqual(state.lastUpdatedAt, 300)
        XCTAssertEqual(state.unreadable, 2)
        XCTAssertTrue(state.hasBarcode)
        XCTAssertEqual(state.active.map(\.id), ["4", "1", "2"])
        XCTAssertEqual(state.used.map(\.id), ["3"])
    }

    func testHasBarcodeIsFalseWhenOnlyExpiredOrUsedHaveBarcodes() {
        let expired = Voucher(
            id: "1",
            code9: "ABC123XY1",
            barcode13: "6674577439187",
            balance: 500,
            expiryAt: now - 1,
            createdAt: 1
        )
        let used = Voucher(
            id: "2",
            code9: "ABC123XY2",
            barcode13: "4901234567894",
            balance: 0,
            expiryAt: now + Voucher.dayMillis,
            createdAt: 2
        )
        let state = HomeUiState.make(vouchers: [expired, used], unreadable: 0, now: now)
        XCTAssertFalse(state.hasBarcode)
    }
}
