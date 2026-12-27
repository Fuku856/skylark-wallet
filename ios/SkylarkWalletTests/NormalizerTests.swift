@testable import SkylarkWallet
import XCTest

final class CodeNormalizerTests: XCTestCase {
    func testNormalizesFullwidthAndSeparators() {
        XCTAssertEqual(CodeNormalizer.normalize("ＡＢＣ－１２３ ｘｙｚ"), "ABC123xyz")
    }

    func testValidatesLengthAndCharacters() {
        XCTAssertTrue(CodeNormalizer.isValid("ABC123xyz"))
        XCTAssertFalse(CodeNormalizer.isValid("ABC123xy"))
        XCTAssertFalse(CodeNormalizer.isValid("ABC123xyzz"))
        XCTAssertFalse(CodeNormalizer.isValid("ABC-123-X"))
    }

    func testSplitsIntoThreeGroups() {
        XCTAssertEqual(CodeNormalizer.split("ABC123XYZ"), ["ABC", "123", "XYZ"])
        XCTAssertNil(CodeNormalizer.split("SHORT"))
    }
}

final class MemoNormalizerTests: XCTestCase {
    func testReplacesControlCharsAndPreservesMidSpaces() {
        XCTAssertEqual(MemoNormalizer.sanitizeInput("家族\nの\t分 "), "家族 の 分 ")
    }

    func testNormalizeCollapsesSpacesAndTrims() {
        XCTAssertEqual(MemoNormalizer.normalize("  家族\n\nの   分  "), "家族 の 分")
    }

    func testLimitsToMaxLength() {
        let long = String(repeating: "あ", count: 50)
        XCTAssertEqual(MemoNormalizer.normalize(long).count, MemoNormalizer.maxLength)
    }
}
