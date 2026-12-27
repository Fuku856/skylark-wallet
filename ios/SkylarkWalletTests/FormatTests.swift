@testable import SkylarkWallet
import XCTest

final class FormatTests: XCTestCase {
    func testFormatsYenWithCommas() {
        XCTAssertEqual(Format.yen(0), "0")
        XCTAssertEqual(Format.yen(1500), "1,500")
        XCTAssertEqual(Format.yen(1234567), "1,234,567")
    }

    func testFormatsDateAndDateTimeInTokyoTimeZone() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let date = calendar.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 23, minute: 59))!
        let millis = Int64(date.timeIntervalSince1970.rounded(.towardZero)) * 1000
        XCTAssertEqual(Format.date(millis), "2027/03/10")
        XCTAssertEqual(Format.dateTime(millis), "2027/03/10 23:59")
    }

    func testFormatsNineCharCodeIntoGroups() {
        XCTAssertEqual(Format.code("ABC123XYZ"), "ABC-123-XYZ")
        XCTAssertEqual(Format.code("INVALID"), "INVALID")
    }
}
