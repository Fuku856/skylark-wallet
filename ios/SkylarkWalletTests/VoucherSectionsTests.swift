@testable import SkylarkWallet
import XCTest

final class VoucherSectionsTests: XCTestCase {
    private let now: Int64 = 1_700_000_000_000

    private func makeVoucher(
        id: String,
        balance: Int? = 1000,
        expiryAt: Int64? = nil,
        barcode13: String? = "6674577439187",
        createdAt: Int64 = 1
    ) -> Voucher {
        Voucher(
            id: id,
            code9: "ABC123XY\(id.prefix(1))",
            barcode13: barcode13,
            balance: balance,
            expiryAt: expiryAt,
            createdAt: createdAt
        )
    }

    func testSeparatesActiveAndUsedAndOrdersProperly() {
        let v1 = makeVoucher(id: "1", balance: 500, expiryAt: now + 1000, createdAt: 1)
        let v2 = makeVoucher(id: "2", balance: 1000, expiryAt: now + 500, createdAt: 2)
        let v3 = makeVoucher(id: "3", balance: 0, expiryAt: now + 100, createdAt: 10)
        let v4 = makeVoucher(id: "4", balance: 0, expiryAt: now + 200, createdAt: 20)
        let v5 = makeVoucher(id: "5", balance: 300, expiryAt: nil, createdAt: 3)

        let sections = VoucherSections.of([v1, v2, v3, v4, v5])
        XCTAssertEqual(sections.active.map(\.id), ["2", "1", "5"])
        XCTAssertEqual(sections.used.map(\.id), ["4", "3"])
    }

    func testBarcodeListFiltersExpiredAndRespectsOrder() {
        let expired = makeVoucher(id: "1", balance: 500, expiryAt: now - 1)
        let high = makeVoucher(id: "2", balance: 2000, expiryAt: now + 1000)
        let low = makeVoucher(id: "3", balance: 500, expiryAt: now + 2000)
        let noBarcode = makeVoucher(id: "4", balance: 100, expiryAt: now + 500, barcode13: nil)

        let sections = VoucherSections.of([expired, high, low, noBarcode])
        XCTAssertEqual(sections.barcodeList(initialId: nil, now: now, order: .expiry).map(\.id), ["2", "3"])
        XCTAssertEqual(sections.barcodeList(initialId: nil, now: now, order: .balance).map(\.id), ["3", "2"])
        XCTAssertEqual(sections.barcodeList(initialId: "1", now: now).map(\.id), ["1"])
    }

    func testKeepOrderPlacesUnknownAtEnd() {
        let a = makeVoucher(id: "a")
        let b = makeVoucher(id: "b")
        let c = makeVoucher(id: "c")
        XCTAssertEqual(VoucherSections.keepOrder([a, b, c], ids: ["c", "a"]).map(\.id), ["c", "a", "b"])
    }

    func testDaysUntilAndCountsToTotal() {
        let almostDay = now + Voucher.dayMillis - 1
        XCTAssertEqual(Voucher.daysUntil(expiryAt: almostDay, now: now), 1)
        XCTAssertEqual(Voucher.daysUntil(expiryAt: now - 1, now: now), -1)
        XCTAssertTrue(makeVoucher(id: "1", balance: 100, expiryAt: now + 1000).countsToTotal(now: now))
        XCTAssertFalse(makeVoucher(id: "2", balance: 0, expiryAt: now + 1000).countsToTotal(now: now))
        XCTAssertFalse(makeVoucher(id: "3", balance: 100, expiryAt: now - 1).countsToTotal(now: now))
        XCTAssertFalse(makeVoucher(id: "4", balance: nil, expiryAt: now + 1000).countsToTotal(now: now))
    }
}
