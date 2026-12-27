@testable import SkylarkWallet
import WebKit
import XCTest

final class OfficialWebViewTests: XCTestCase {
    func testAllowsInitialLoadForAboutBlank() {
        XCTAssertTrue(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: false,
                isMainFrame: true,
                navigationType: .other,
                urlString: "about:blank"
            )
        )
    }

    func testAllowsInitialLoadForAllowedHost() {
        XCTAssertTrue(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: false,
                isMainFrame: true,
                navigationType: .other,
                urlString: "https://\(LookupHost.host)/"
            )
        )
    }

    func testBlocksSecondOtherNavigationAsRedirect() {
        XCTAssertFalse(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: true,
                isMainFrame: true,
                navigationType: .other,
                urlString: "https://\(LookupHost.host)/result"
            )
        )
    }

    func testBlocksLinkActivatedNavigation() {
        XCTAssertFalse(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: false,
                isMainFrame: true,
                navigationType: .linkActivated,
                urlString: "https://\(LookupHost.host)/"
            )
        )
    }

    func testBlocksSubframeNavigation() {
        XCTAssertFalse(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: false,
                isMainFrame: false,
                navigationType: .other,
                urlString: "https://\(LookupHost.host)/"
            )
        )
    }

    func testBlocksExternalHostOnInitialLoad() {
        XCTAssertFalse(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: false,
                isMainFrame: true,
                navigationType: .other,
                urlString: "https://example.com/"
            )
        )
    }

    func testBlocksNilUrlOnInitialLoad() {
        XCTAssertFalse(
            OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: false,
                isMainFrame: true,
                navigationType: .other,
                urlString: nil
            )
        )
    }
}
