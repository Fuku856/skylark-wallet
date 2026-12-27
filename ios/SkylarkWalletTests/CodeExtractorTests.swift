@testable import SkylarkWallet
import XCTest

final class CodeExtractorTests: XCTestCase {
    func testExtractsHyphenSpaceAndFullwidthFormattedCodes() {
        let text = """
        1枚目: ABC-123-XYZ
        2枚目: def 456 uvw
        3枚目: ＡＢ１－ＣＤ２－ＥＦ３
        4枚目: 987‐654ー321
        """
        XCTAssertEqual(
            CodeExtractor.extract(text),
            ["ABC123XYZ", "def456uvw", "AB1CD2EF3", "987654321"]
        )
    }

    func testExtractsPlainNineCharCodesWithDigitsAndIgnoresPureWords() {
        let text = "copyright available ABC123XYZ 123456789 important"
        XCTAssertEqual(CodeExtractor.extract(text), ["ABC123XYZ", "123456789"])
    }

    func testIgnoresUrlsPhoneNumbersAndDates() {
        let text = """
        詳細: https://example.com/ABC123XYZ/page?code=999888777
        お問い合わせ: 0570-550-098 / 090-1234-5678
        発行日: 2026-12-26
        ご優待番号: Z1Y-2X3-W4V
        """
        XCTAssertEqual(CodeExtractor.extract(text), ["Z1Y2X3W4V"])
    }

    func testKeepsFirstOccurrenceOrderAndRemovesDuplicates() {
        let text = "BBB-222-CCC AAA-111-DDD BBB-222-CCC AAA111DDD"
        XCTAssertEqual(CodeExtractor.extract(text), ["BBB222CCC", "AAA111DDD"])
    }

    func testIgnoresLongerAlphanumericTokens() {
        let text = "ORDER123456789 ABCD-123-EFG 123-456-7890"
        XCTAssertTrue(CodeExtractor.extract(text).isEmpty)
    }

    func testIgnoresMixedHyphenAndSpaceSeparators() {
        XCTAssertTrue(CodeExtractor.extract("EFG 123-456").isEmpty)
        XCTAssertTrue(CodeExtractor.extract("123-456 EFG").isEmpty)
    }

    func testReturnsEveryCodeWithoutLimit() {
        let input = (0...119).map { index -> String in
            let n = String(format: "%09d", index)
            let chars = Array(n)
            return "\(String(chars[0..<3]))-\(String(chars[3..<6]))-\(String(chars[6..<9]))"
        }.joined(separator: "\n")
        XCTAssertEqual(CodeExtractor.extract(input).count, 120)
    }

    func testIgnoresThreeLetterWordsWithoutDigits() {
        XCTAssertTrue(CodeExtractor.extract("How are you").isEmpty)
        XCTAssertTrue(CodeExtractor.extract("the-new-app").isEmpty)
    }

    func testFindsSpacedCodesNextToThreeLetterWords() {
        XCTAssertEqual(CodeExtractor.extract("the ABC 123 XYZ"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("ABC 123 XYZ for you"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("the new ABC 123 XYZ for"), ["ABC123XYZ"])
        XCTAssertEqual(
            CodeExtractor.extract("ABC 123 XYZ and DEF 456 UVW"),
            ["ABC123XYZ", "DEF456UVW"]
        )
    }

    func testSplitsConsecutiveSpacedCodesOnOneLine() {
        XCTAssertEqual(
            CodeExtractor.extract("aB1 cD2 eF3 GHI 456 JKL"),
            ["aB1cD2eF3", "GHI456JKL"]
        )
    }

    func testExtractsCodesRightAfterLongVowelMark() {
        XCTAssertEqual(CodeExtractor.extract("クーポンナンバーABC-123-XYZ"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("ナンバーABC123XYZ"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("ナンバーABC 123 XYZ"), ["ABC123XYZ"])
    }

    func testKeepsCodesThatFollowUrlWithoutSpace() {
        XCTAssertEqual(CodeExtractor.extract("詳細（https://example.com/foo）ABC-123-XYZ"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("https://www.skylarkyutaiken.com/ご優待番号:ABC-123-XYZ"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("https://example.com/foo：ABC-123-XYZ"), ["ABC123XYZ"])
        XCTAssertEqual(CodeExtractor.extract("\"https://example.com/foo\"ABC-123-XYZ"), ["ABC123XYZ"])
    }

    func testReturnsEmptyListForBlankText() {
        XCTAssertTrue(CodeExtractor.extract("").isEmpty)
        XCTAssertTrue(CodeExtractor.extract("   \n\t ").isEmpty)
    }
}
