@testable import SkylarkWallet
import SwiftSoup
import XCTest

final class ResultParserTests: XCTestCase {
    private func readFixture(_ name: String) throws -> String {
        let bundle = Bundle(for: Self.self)
        guard let url = bundle.url(forResource: name, withExtension: nil, subdirectory: "skylark")
            ?? bundle.url(forResource: name, withExtension: nil)
        else {
            XCTFail("Fixture not found: \(name)")
            throw NSError(domain: "Fixture", code: 1)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func jst(
        _ y: Int,
        _ mo: Int,
        _ d: Int,
        _ h: Int,
        _ mi: Int,
        _ s: Int = 0,
        ms: Int = 0
    ) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ResultParser.tokyoTimeZone
        let date = calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
        return Int64(date.timeIntervalSince1970.rounded(.towardZero)) * 1000 + Int64(ms)
    }

    func testParsesResultSample() throws {
        let outcome = ResultParser.parse(try readFixture("result_sample.html"))
        guard case let .success(result) = outcome else {
            return XCTFail("Expected success, got \(outcome)")
        }
        XCTAssertEqual(result.balance, 0)
        XCTAssertEqual(result.barcode13, "6674577439187")
        XCTAssertEqual(result.expiryAt, jst(2027, 3, 10, 23, 59, 59, ms: 999))
        XCTAssertEqual(result.balanceCheckedAt, jst(2026, 10, 19, 14, 29))
    }

    func testFallsBackToTextRegexWhenSelectorsDoNotMatch() throws {
        let outcome = ResultParser.parse(try readFixture("result_fallback.html"))
        guard case let .success(result) = outcome else {
            return XCTFail("Expected success, got \(outcome)")
        }
        XCTAssertEqual(result.balance, 1500)
        XCTAssertEqual(result.barcode13, "4901234567894")
        XCTAssertEqual(result.expiryAt, jst(2027, 3, 10, 23, 59, 59, ms: 999))
        XCTAssertEqual(result.balanceCheckedAt, jst(2026, 10, 19, 11, 5))
    }

    func testRejectsBarcodeWithWrongCheckDigit() throws {
        let html = try readFixture("result_sample.html").replacingOccurrences(of: "6674577439187", with: "6674577439188")
        XCTAssertEqual(ResultParser.parse(html), .unknown)
    }

    func testTreatsRedisplayedFormWithoutErrorAsCaptchaMismatch() throws {
        XCTAssertEqual(ResultParser.parse(try readFixture("input.html")), .captchaMismatch(message: nil))
    }

    func testDetectsRecaptchaInputForm() throws {
        XCTAssertTrue(ResultParser.isInputForm(doc: try SwiftSoup.parse(readFixture("input.html"))))
        XCTAssertFalse(ResultParser.isInputForm(doc: try SwiftSoup.parse(readFixture("result_sample.html"))))
    }

    func testRecaptchaFormWithVerificationErrorIsCaptchaMismatch() throws {
        let html = try readFixture("input.html").replacingOccurrences(
            of: "<div class=\"notice\">",
            with: "<p class=\"err\">認証に失敗しました。</p><div class=\"notice\">"
        )
        XCTAssertEqual(ResultParser.parse(html), .captchaMismatch(message: "認証に失敗しました。"))
    }

    func testRecaptchaFormWithCodeErrorIsInvalidCode() throws {
        let html = try readFixture("input.html").replacingOccurrences(
            of: "<div class=\"notice\">",
            with: "<p class=\"err\">ご優待番号が正しくありません。</p><div class=\"notice\">"
        )
        XCTAssertEqual(ResultParser.parse(html), .invalidCode(message: "ご優待番号が正しくありません。"))
    }

    func testSuspensionNoticeIsSuspendedNotInvalidCode() throws {
        let notice = "現在、システム上の確認手続きのため、ご入力いただいた番号のお取り扱いを一時停止しております。 [すかいらーく優待券管理センター]"
        let html = try readFixture("input.html").replacingOccurrences(
            of: "<div class=\"notice\">",
            with: "<p class=\"err\">\(notice)</p><div class=\"notice\">"
        )
        XCTAssertEqual(ResultParser.parse(html), .suspended(message: notice))
    }

    func testSelectorReportExcludesSensitiveValues() throws {
        let report = ResultParser.selectorReport(try readFixture("result_sample.html"))
        XCTAssertTrue(report.contains("balance="))
        XCTAssertTrue(report.contains("barcodeImage=selector"))
        XCTAssertFalse(report.contains("6674577439187"))
    }

    func testCaptchaErrorMessageIsCaptchaMismatch() throws {
        XCTAssertEqual(
            ResultParser.parse(try readFixture("error_captcha.html")),
            .captchaMismatch(message: "画像の番号が正しくありません。")
        )
    }

    func testCodeErrorMessageIsInvalidCode() throws {
        XCTAssertEqual(
            ResultParser.parse(try readFixture("error_code.html")),
            .invalidCode(message: "ご優待番号が正しくありません。")
        )
    }

    func testCodeErrorWinsWhenShownWithCaptchaError() throws {
        let html = try readFixture("error_code.html").replacingOccurrences(
            of: "<p class=\"err\">ご優待番号が正しくありません。</p>",
            with: "<p class=\"err\">ご優待番号が正しくありません。</p><p class=\"err\">画像の番号が正しくありません。</p>"
        )
        XCTAssertEqual(ResultParser.parse(html), .invalidCode(message: "ご優待番号が正しくありません。"))
    }

    func testUnrecognizedErrorMessageIsCaptchaMismatch() throws {
        let html = try readFixture("error_code.html").replacingOccurrences(
            of: "ご優待番号が正しくありません。",
            with: "入力された番号が違います。"
        )
        XCTAssertEqual(ResultParser.parse(html), .captchaMismatch(message: "入力された番号が違います。"))
    }

    func testDetectsMaintenancePages() throws {
        XCTAssertEqual(ResultParser.parse(try readFixture("maintenance.html")), .maintenance)
        XCTAssertEqual(ResultParser.parse(try readFixture("maintenance_actual.html")), .maintenance)
    }

    func testDetectsMaintenanceFromJapaneseBodyAlone() throws {
        let doc = try SwiftSoup.parse(readFixture("maintenance_actual.html"))
        try doc.select("title").remove()
        XCTAssertTrue(ResultParser.isMaintenance(doc: doc))
    }

    func testUnexpectedPageIsUnknown() {
        XCTAssertEqual(ResultParser.parse("<html><body><p>Not Found</p></body></html>"), .unknown)
    }

    func testExpiryToleratesSpacingAndFullwidthDigits() {
        let expected = jst(2027, 3, 10, 23, 59, 59, ms: 999)
        XCTAssertEqual(ResultParser.parseExpiry("2027 年 03月 10日 23時59分迄"), expected)
        XCTAssertEqual(ResultParser.parseExpiry("2027年3月10日23時59分迄"), expected)
        XCTAssertEqual(ResultParser.parseExpiry("２０２７年 ０３月 １０日 ２３時５９分迄"), expected)
        XCTAssertNil(ResultParser.parseExpiry("2027年3月10日"))
    }

    func testCheckedTimeHandlesAmPmAndTwelveOClock() {
        XCTAssertEqual(ResultParser.parseCheckedAt("2026年 10月 19日 午後2:29時点の残高"), jst(2026, 10, 19, 14, 29))
        XCTAssertEqual(ResultParser.parseCheckedAt("2026年 10月 19日 午前12:05時点の残高"), jst(2026, 10, 19, 0, 5))
        XCTAssertEqual(ResultParser.parseCheckedAt("2026年 10月 19日 午後12:05時点の残高"), jst(2026, 10, 19, 12, 5))
        XCTAssertEqual(ResultParser.parseCheckedAt("2026年10月19日 9：00 時点の残高"), jst(2026, 10, 19, 9, 0))
    }
}
