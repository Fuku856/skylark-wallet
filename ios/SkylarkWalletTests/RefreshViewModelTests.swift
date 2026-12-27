@testable import SkylarkWallet
import XCTest

private final class InMemoryVoucherRepository: VoucherRepositoryProtocol, @unchecked Sendable {
    var items: [Voucher] = []

    func observeVouchers() -> AsyncStream<[Voucher]> { AsyncStream { $0.yield(items); $0.finish() } }
    func getVouchers() async -> [Voucher] { items }
    func getVoucher(id: String) async -> Voucher? { items.first { $0.id == id } }
    func findByCode(_ code9: String) async -> Voucher? { items.first { $0.code9 == code9 } }
    func add(code9: String, memo: String) async throws -> Voucher {
        let v = Voucher(id: UUID().uuidString, code9: code9, memo: memo, createdAt: 1)
        items.append(v)
        return v
    }
    func addAll(codes: [String], memo: String) async throws -> [Voucher] {
        var added: [Voucher] = []
        for c in codes {
            let v = Voucher(id: UUID().uuidString, code9: c, memo: memo, createdAt: 1)
            items.append(v)
            added.append(v)
        }
        return added
    }
    func saveResult(id: String, result: VoucherResult, html: String) async throws {}
    func markError(id: String, message: String) async throws {}
    func updateMemo(id: String, memo: String) async throws {}
    func getResultHtml(id: String) async -> String? { nil }
    func delete(id: String) async throws { items.removeAll { $0.id == id } }
    func observeUnreadableCount() -> AsyncStream<Int> { AsyncStream { $0.yield(0); $0.finish() } }
    func deleteUnreadable() async throws {}
    func exportBackup() async -> [VoucherBackup] { [] }
    func importBackup(_ entries: [VoucherBackup]) async throws -> ImportSummary {
        ImportSummary(added: 0, skippedDuplicate: 0, skippedInvalid: 0)
    }
}

@MainActor
final class RefreshViewModelTests: XCTestCase {
    func testTermsRequiredBlocksLookup() async {
        let repo = InMemoryVoucherRepository()
        let v = Voucher(id: "1", code9: "ABC123XYZ", createdAt: 1)
        repo.items = [v]
        let vm = RefreshViewModel(
            repository: repo,
            saveLookupResult: SaveLookupResultUseCase(repository: repo),
            isTermsAgreed: { false },
            intervalNanoseconds: 0
        )
        vm.refreshOne(voucherId: "1")
        guard await waitUntil(description: "termsRequired event", { vm.latestEvent == .termsRequired }) else { return }
        XCTAssertFalse(vm.isActive)
        XCTAssertEqual(vm.latestEvent, .termsRequired)
    }

    func testNetworkErrorCreatesRetryPointAndMaintainsStateTransitions() async {
        let repo = InMemoryVoucherRepository()
        let v = Voucher(id: "1", code9: "ABC123XYZ", createdAt: 1)
        repo.items = [v]
        let vm = RefreshViewModel(
            repository: repo,
            saveLookupResult: SaveLookupResultUseCase(repository: repo),
            isTermsAgreed: { true },
            intervalNanoseconds: 0
        )
        vm.refreshOne(voucherId: "1")
        guard await waitUntil(description: "loadingPage phase", { vm.activeState?.phase == .loadingPage }) else { return }
        XCTAssertEqual(vm.activeState?.phase, .loadingPage)

        vm.onInputReady()
        XCTAssertEqual(vm.activeState?.phase, .awaitingCheck)

        vm.onSubmitting()
        XCTAssertEqual(vm.activeState?.phase, .submitting)

        vm.onPageProblem(.network)
        XCTAssertFalse(vm.isActive)
        if case let .failed(_, _, canRetry, _) = vm.latestEvent {
            XCTAssertTrue(canRetry)
        } else {
            XCTFail("Expected retryable network failure, got \(String(describing: vm.latestEvent))")
        }

        vm.retry()
        XCTAssertTrue(vm.isActive)
        XCTAssertEqual(vm.activeState?.phase, .loadingPage)
    }

    func testSkipIsIgnoredDuringSaving() async {
        let repo = InMemoryVoucherRepository()
        let v1 = Voucher(id: "1", code9: "ABC123XY1", createdAt: 1)
        let v2 = Voucher(id: "2", code9: "ABC123XY2", createdAt: 2)
        repo.items = [v1, v2]
        let vm = RefreshViewModel(
            repository: repo,
            saveLookupResult: SaveLookupResultUseCase(repository: repo),
            isTermsAgreed: { true },
            intervalNanoseconds: 200_000_000
        )
        vm.refreshAll()
        guard await waitUntil(description: "loadingPage phase", { vm.activeState?.phase == .loadingPage }) else { return }
        vm.onInputReady()
        vm.onSubmitting()
        vm.onResultPage(html: "<html><body><p>bad</p></body></html>", url: LookupHost.inputUrl, cookie: nil)
        XCTAssertEqual(vm.activeState?.phase, .saving)
        vm.skip()
        XCTAssertTrue(vm.isActive)
        XCTAssertEqual(vm.activeState?.target.id, "1")
        guard await waitUntil(description: "lookup finished after parse failure", { !vm.isActive }) else { return }
        XCTAssertFalse(vm.isActive)
        if case .failed = vm.latestEvent {
            // parseFailure で終了（skip による 2 枚目遷移ではない）
        } else {
            XCTFail("Expected parseFailure failed event, got \(String(describing: vm.latestEvent))")
        }
    }

    func testOfficialModeQueuesBothUpdatedAndOpenOfficialEvents() async {
        let repo = InMemoryVoucherRepository()
        let v = Voucher(id: "1", code9: "ABC123XYZ", createdAt: 1)
        repo.items = [v]
        let vm = RefreshViewModel(
            repository: repo,
            saveLookupResult: SaveLookupResultUseCase(repository: repo),
            isTermsAgreed: { true },
            intervalNanoseconds: 0
        )
        vm.refreshOne(voucherId: "1", official: true)
        guard await waitUntil(description: "loadingPage phase", { vm.activeState?.phase == .loadingPage }) else { return }
        vm.onInputReady()
        vm.onSubmitting()

        let resultHtml = """
        <html><body>
        <hgroup class="ticket"><p class="val">1,500円</p></hgroup>
        <div class="bcode"><span>6674577439187</span></div>
        </body></html>
        """
        vm.onResultPage(html: resultHtml, url: LookupHost.inputUrl, cookie: nil)
        guard await waitUntil(description: "updated and openOfficial events", {
            vm.pendingEvents.count == 2 && !vm.isActive
        }) else { return }

        XCTAssertEqual(vm.pendingEvents.count, 2)
        XCTAssertEqual(vm.latestEvent, .updated(voucher: v, balance: 1500))
        vm.consumeEvent()
        XCTAssertEqual(vm.latestEvent, .openOfficial(voucherId: "1"))
        vm.consumeEvent()
        XCTAssertNil(vm.latestEvent)
    }
}
