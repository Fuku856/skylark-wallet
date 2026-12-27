@testable import SkylarkWallet
import XCTest

final class Ean13Tests: XCTestCase {
    func testValidatesCheckDigit() {
        XCTAssertTrue(Ean13.isValid("6674577439187"))
        XCTAssertTrue(Ean13.isValid("4901234567894"))
        XCTAssertFalse(Ean13.isValid("6674577439180"))
        XCTAssertFalse(Ean13.isValid("667457743918"))
        XCTAssertFalse(Ean13.isValid("66745774391A7"))
    }

    func testComputesCheckDigit() {
        XCTAssertEqual(Ean13.checkDigit(first12: "667457743918"), 7)
        XCTAssertEqual(Ean13.checkDigit(first12: "490123456789"), 4)
        XCTAssertNil(Ean13.checkDigit(first12: "123"))
    }

    func testEncodesModulesWithStandardGuards() {
        let modules = Ean13.encodeModules("4901234567894")
        XCTAssertNotNil(modules)
        guard let m = modules else { return }
        XCTAssertEqual(m.count, 95)
        // スタートガード: 101
        XCTAssertEqual(Array(m[0..<3]), [true, false, true])
        // センターガード: 01010
        XCTAssertEqual(Array(m[45..<50]), [false, true, false, true, false])
        // エンドガード: 101
        XCTAssertEqual(Array(m[92..<95]), [true, false, true])

        // 既知の EAN-13 (4901234567894) のモジュール列を文字列比較で検証
        // First digit 4 -> parity pattern L G L L G G
        // Left:  L(9)=0001011 G(0)=0100111 L(1)=0011001 L(2)=0010011 G(3)=0100001 G(4)=0011101
        // Right: R(5)=1001110 R(6)=1010000 R(7)=1000100 R(8)=1001000 R(9)=1110100 R(4)=1011100
        let expected =
            "101" +
            "0001011" + "0100111" + "0011001" + "0010011" + "0100001" + "0011101" +
            "01010" +
            "1001110" + "1010000" + "1000100" + "1001000" + "1110100" + "1011100" +
            "101"
        let actual = m.map { $0 ? "1" : "0" }.joined()
        XCTAssertEqual(actual, expected)
    }

    func testEncodeModulesRejectsInvalidCode() {
        XCTAssertNil(Ean13.encodeModules("6674577439180"))
        XCTAssertNil(Ean13.encodeModules("12345"))
    }
}
