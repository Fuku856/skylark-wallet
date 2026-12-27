@testable import SkylarkWallet
import XCTest

final class LookupHostTests: XCTestCase {
    func testAllowsSitePagesOverHttps() {
        XCTAssertTrue(LookupHost.isAllowed(LookupHost.inputUrl))
        XCTAssertTrue(LookupHost.isAllowed("https://www.skylarkyutaiken.com/input?x=1"))
        XCTAssertTrue(LookupHost.isAllowed("HTTPS://WWW.SKYLARKYUTAIKEN.COM/"))
    }

    func testRejectsOtherHostsAndSchemes() {
        XCTAssertFalse(LookupHost.isAllowed(nil))
        XCTAssertFalse(LookupHost.isAllowed(""))
        XCTAssertFalse(LookupHost.isAllowed("http://www.skylarkyutaiken.com/input"))
        XCTAssertFalse(LookupHost.isAllowed("https://skylarkyutaiken.com/input"))
        XCTAssertFalse(LookupHost.isAllowed("https://www.skylarkyutaiken.com.example.com/input"))
        XCTAssertFalse(LookupHost.isAllowed("https://www.google.com/recaptcha/enterprise.js"))
        XCTAssertFalse(LookupHost.isAllowed("about:blank"))
        XCTAssertFalse(LookupHost.isAllowed("javascript:alert(1)"))
    }

    func testRejectsUserInfoAndExplicitPorts() {
        XCTAssertFalse(LookupHost.isAllowed("https://user@www.skylarkyutaiken.com/input"))
        XCTAssertFalse(LookupHost.isAllowed("https://www.skylarkyutaiken.com:8443/input"))
        XCTAssertFalse(LookupHost.isAllowed("https://evil.example@www.skylarkyutaiken.com/"))
    }
}

final class LookupScriptTests: XCTestCase {
    func testFillRejectsInvalidCode() {
        XCTAssertNil(LookupScript.fill(code9: "SHORT", agree: true, viewWidthPt: 390))
    }

    func testFillEmbedsSplitCodeAndAgreeFlag() {
        let js = LookupScript.fill(code9: "ABC123XYZ", agree: true, viewWidthPt: 390)
        XCTAssertNotNil(js)
        XCTAssertTrue(js?.contains("\"ABC\",\"123\",\"XYZ\"") == true)
        XCTAssertTrue(js?.contains("agree && true") == true)
        XCTAssertTrue(js?.contains("window.__skylarkSetAnchorScale(") == true)
    }

    func testAnchorScaleClampsToSafeRange() {
        let maxScale = Float(1024.0 * 0.9 / 304.0)
        XCTAssertEqual(LookupScript.anchorScale(viewWidthPt: 0), maxScale, accuracy: 0.001)
        XCTAssertEqual(LookupScript.anchorScale(viewWidthPt: 2000), 1.0, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(LookupScript.anchorScale(viewWidthPt: 390), 1.0)
        XCTAssertLessThanOrEqual(LookupScript.anchorScale(viewWidthPt: 390), maxScale)
    }

    func testHttpErrorMapping() {
        XCTAssertEqual(LookupPageDriver.httpErrorProblem(statusCode: 403), .rateLimited)
        XCTAssertEqual(LookupPageDriver.httpErrorProblem(statusCode: 429), .rateLimited)
        XCTAssertEqual(LookupPageDriver.httpErrorProblem(statusCode: 503), .maintenance)
        XCTAssertNil(LookupPageDriver.httpErrorProblem(statusCode: 404))
        XCTAssertNil(LookupPageDriver.httpErrorProblem(statusCode: 500))
    }
}
