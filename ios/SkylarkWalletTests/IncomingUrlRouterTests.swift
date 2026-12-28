@testable import SkylarkWallet
import Foundation
import XCTest

final class IncomingUrlRouterTests: XCTestCase {
    func testParsesSkylarkWalletImportScheme() {
        let url = URL(string: "skylarkwallet://import?text=ABC123XYZ")!
        XCTAssertEqual(IncomingUrlRouter.parse(url), .importText("ABC123XYZ"))

        let upper = URL(string: "SKYLARKWALLET://IMPORT?text=XYZ789ABC")!
        XCTAssertEqual(IncomingUrlRouter.parse(upper), .importText("XYZ789ABC"))
    }

    func testParsesSkwbFileUrlCaseInsensitively() {
        let lower = URL(fileURLWithPath: "/tmp/backup.skwb")
        XCTAssertEqual(IncomingUrlRouter.parse(lower), .importBackupFile(lower))

        let upper = URL(fileURLWithPath: "/tmp/BACKUP.SKWB")
        XCTAssertEqual(IncomingUrlRouter.parse(upper), .importBackupFile(upper))
    }

    func testIgnoresNonSkwbFileUrlAndUnknownScheme() {
        XCTAssertNil(IncomingUrlRouter.parse(URL(fileURLWithPath: "/tmp/notes.txt")))
        XCTAssertNil(IncomingUrlRouter.parse(URL(fileURLWithPath: "/tmp/folder.skwb", isDirectory: true)))
        XCTAssertNil(IncomingUrlRouter.parse(URL(string: "https://example.com/backup.skwb")!))
        XCTAssertNil(IncomingUrlRouter.parse(URL(string: "skylarkwallet://other?text=ABC123XYZ")!))
        XCTAssertNil(IncomingUrlRouter.parse(URL(string: "skylarkwallet://import?text=%20%20")!))
    }

    func testTrimsAndTruncatesLongImportText() {
        let longText = String(repeating: "A", count: CodeExtractor.maxInputLength + 50)
        var components = URLComponents()
        components.scheme = "skylarkwallet"
        components.host = "import"
        components.queryItems = [URLQueryItem(name: "text", value: longText)]
        let url = components.url!

        let expected = String(longText.prefix(CodeExtractor.maxInputLength))
        XCTAssertEqual(IncomingUrlRouter.parse(url), .importText(expected))
    }
}
