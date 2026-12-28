@testable import SkylarkWallet
import CryptoKit
import Foundation
import UserNotifications
import XCTest

private final class MockNotificationCenter: UserNotificationCenterProtocol, @unchecked Sendable {
    private enum MockError: Error {
        case scheduledFailure
    }

    private let lock = NSLock()
    private var _status: NotificationAuthorizationState
    private var _grantOnRequest: Bool
    private var _pending: [UNNotificationRequest] = []
    private var _requestAuthCallCount = 0
    private var _removedIdentifiersHistory: [[String]] = []
    private var _failingIdentifiers: Set<String> = []
    private var _addDelayNanoseconds: UInt64 = 0
    private var _addCallCount = 0

    init(
        status: NotificationAuthorizationState = .notDetermined,
        grantOnRequest: Bool = true
    ) {
        self._status = status
        self._grantOnRequest = grantOnRequest
    }

    var pendingIdentifiers: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _pending.map(\.identifier)
    }

    var requestAuthCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _requestAuthCallCount
    }

    var removedIdentifiersHistory: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return _removedIdentifiersHistory
    }

    var addCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _addCallCount
    }

    func setPending(_ requests: [UNNotificationRequest]) {
        lock.lock()
        _pending = requests
        lock.unlock()
    }

    func setFailingIdentifiers(_ identifiers: Set<String>) {
        lock.lock()
        _failingIdentifiers = identifiers
        lock.unlock()
    }

    func setAddDelayNanoseconds(_ delay: UInt64) {
        lock.lock()
        _addDelayNanoseconds = delay
        lock.unlock()
    }

    func authorizationStatus() async -> NotificationAuthorizationState {
        lock.lock()
        defer { lock.unlock() }
        return _status
    }

    func requestAuthorization() async throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        _requestAuthCallCount += 1
        if _grantOnRequest {
            _status = .authorized
            return true
        } else {
            _status = .denied
            return false
        }
    }

    func pendingNotificationIdentifiers() async -> [String] {
        pendingIdentifiers
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        lock.lock()
        _removedIdentifiersHistory.append(identifiers)
        let idSet = Set(identifiers)
        _pending.removeAll { idSet.contains($0.identifier) }
        lock.unlock()
    }

    func add(_ request: UNNotificationRequest) async throws {
        let delay: UInt64
        let shouldFail: Bool
        lock.lock()
        _addCallCount += 1
        delay = _addDelayNanoseconds
        shouldFail = _failingIdentifiers.contains(request.identifier)
        lock.unlock()

        if delay > 0 {
            try await Task.sleep(nanoseconds: delay)
        }
        if shouldFail {
            throw MockError.scheduledFailure
        }

        lock.lock()
        _pending.removeAll { $0.identifier == request.identifier }
        _pending.append(request)
        lock.unlock()
    }
}

final class ExpiryNotificationSchedulerTests: XCTestCase {
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!
    private var fixedNow: Int64!

    override func setUp() {
        super.setUp()
        defaultsSuiteName = "app.skylark.wallet.tests.notify.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ExpiryNotificationPlanner.tokyoTimeZone
        let date = calendar.date(
            from: DateComponents(
                calendar: calendar,
                timeZone: ExpiryNotificationPlanner.tokyoTimeZone,
                year: 2027,
                month: 1,
                day: 15,
                hour: 12
            )
        )!
        fixedNow = Int64((date.timeIntervalSince1970 * 1000.0).rounded(.towardZero))
    }

    override func tearDown() {
        if let defaultsSuiteName {
            defaults?.removePersistentDomain(forName: defaultsSuiteName)
        }
        super.tearDown()
    }

    private func makeFutureExpiry(daysAfterNow: Int64) -> Int64 {
        fixedNow + daysAfterNow * Voucher.dayMillis
    }

    private func makeRepository() throws -> VoucherRepository {
        let db = try AppDatabase.inMemory()
        let cipher = KeychainAeadCipher(key: SymmetricKey(size: .bits256))
        return VoucherRepository(database: db, cipher: cipher)
    }

    @MainActor
    func testEnableRequestsAuthorizationAndSchedulesNotifications() async throws {
        let repo = try makeRepository()
        let voucher = try await repo.add(code9: "ABC123XYZ", memo: "しゃぶ葉")
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 1000,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: fixedNow
            ),
            html: ""
        )

        let settings = SettingsRepository(defaults: defaults)
        let center = MockNotificationCenter(status: .notDetermined, grantOnRequest: true)
        let now = fixedNow!
        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )

        let enabled = await scheduler.setEnabled(true)

        XCTAssertTrue(enabled)
        XCTAssertTrue(settings.settings.expiryNotification)
        XCTAssertEqual(scheduler.authorizationState, .authorized)
        XCTAssertEqual(center.requestAuthCallCount, 1)
        XCTAssertEqual(
            Set(center.pendingIdentifiers),
            Set(["expiry:\(voucher.id):30", "expiry:\(voucher.id):7"])
        )
    }

    @MainActor
    func testEnableDeniedKeepsSettingOff() async throws {
        let repo = try makeRepository()
        let voucher = try await repo.add(code9: "ABC123XYZ", memo: "ジョナサン")
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 1000,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: fixedNow
            ),
            html: ""
        )

        let settings = SettingsRepository(defaults: defaults)
        let center = MockNotificationCenter(status: .notDetermined, grantOnRequest: false)
        let now = fixedNow!
        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )

        let enabled = await scheduler.setEnabled(true)

        XCTAssertFalse(enabled)
        XCTAssertFalse(settings.settings.expiryNotification)
        XCTAssertEqual(scheduler.authorizationState, .denied)
        XCTAssertTrue(center.pendingIdentifiers.isEmpty)
    }

    @MainActor
    func testDisableRemovesOnlyExpiryPrefixNotifications() async throws {
        let repo = try makeRepository()
        let settings = SettingsRepository(defaults: defaults)
        let center = MockNotificationCenter(status: .authorized)

        let content = UNMutableNotificationContent()
        content.title = "Other"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let otherRequest = UNNotificationRequest(identifier: "other:1", content: content, trigger: trigger)
        let expiryRequest = UNNotificationRequest(identifier: "expiry:v1:30", content: content, trigger: trigger)
        center.setPending([otherRequest, expiryRequest])

        settings.setExpiryNotification(true)
        let now = fixedNow!
        settings.setNotifiedKeys([
            ExpiryNotificationPlanner.notifiedKey(voucherId: "v1", thresholdDays: 30, fireAtMillis: now + 10_000),
            ExpiryNotificationPlanner.notifiedKey(voucherId: "v1", thresholdDays: 7, fireAtMillis: now - 10_000),
        ])

        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )

        let ok = await scheduler.setEnabled(false)

        XCTAssertTrue(ok)
        XCTAssertFalse(settings.settings.expiryNotification)
        XCTAssertEqual(center.pendingIdentifiers, ["other:1"])
        XCTAssertEqual(
            settings.notifiedKeys(),
            [ExpiryNotificationPlanner.notifiedKey(voucherId: "v1", thresholdDays: 7, fireAtMillis: now - 10_000)]
        )
    }

    @MainActor
    func testObservingVoucherChangesAutomaticallyResyncsNotifications() async throws {
        let repo = try makeRepository()
        let settings = SettingsRepository(defaults: defaults)
        settings.setExpiryNotification(true)
        let center = MockNotificationCenter(status: .authorized)
        let now = fixedNow!
        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )
        scheduler.startObserving()
        defer { scheduler.stopObserving() }

        // 1. 券を追加して期限・残高を保存すると通知が予約される
        let voucher = try await repo.add(code9: "ABC123XYZ", memo: "夢庵")
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 1000,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: now
            ),
            html: ""
        )
        guard await waitUntil(description: "expiry notifications scheduled", {
            Set(center.pendingIdentifiers) == Set(["expiry:\(voucher.id):30", "expiry:\(voucher.id):7"])
        }) else { return }

        // 2. 使用済み（残高0円）に更新すると通知が解除される
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 0,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: now
            ),
            html: ""
        )
        guard await waitUntil(description: "expiry notifications cleared for used voucher", {
            center.pendingIdentifiers.isEmpty
        }) else { return }

        // 3. 残高ありに戻すと再び予約され、削除すると再び解除される
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 500,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: now
            ),
            html: ""
        )
        guard await waitUntil(description: "expiry notifications rescheduled", {
            Set(center.pendingIdentifiers) == Set(["expiry:\(voucher.id):30", "expiry:\(voucher.id):7"])
        }) else { return }

        try await repo.delete(id: voucher.id)
        guard await waitUntil(description: "expiry notifications cleared after delete", {
            center.pendingIdentifiers.isEmpty
        }) else { return }
    }

    @MainActor
    func testResyncRemovesOnlyObsoleteExpiryNotifications() async throws {
        let repo = try makeRepository()
        let voucher = try await repo.add(code9: "ABC123XYZ", memo: "ガスト")
        let now = fixedNow!
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 1000,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: now
            ),
            html: ""
        )

        let settings = SettingsRepository(defaults: defaults)
        settings.setExpiryNotification(true)
        let center = MockNotificationCenter(status: .authorized)

        let content = UNMutableNotificationContent()
        content.title = "Existing"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        center.setPending([
            UNNotificationRequest(identifier: "expiry:\(voucher.id):30", content: content, trigger: trigger),
            UNNotificationRequest(identifier: "expiry:\(voucher.id):7", content: content, trigger: trigger),
            UNNotificationRequest(identifier: "expiry:old:30", content: content, trigger: trigger),
            UNNotificationRequest(identifier: "other:1", content: content, trigger: trigger),
        ])

        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )

        await scheduler.resync()

        XCTAssertEqual(center.removedIdentifiersHistory, [["expiry:old:30"]])
        XCTAssertEqual(
            Set(center.pendingIdentifiers),
            Set(["expiry:\(voucher.id):30", "expiry:\(voucher.id):7", "other:1"])
        )
    }

    @MainActor
    func testFailedScheduleExcludesKeyFromNotifiedKeys() async throws {
        let repo = try makeRepository()
        let voucher = try await repo.add(code9: "ABC123XYZ", memo: "バーミヤン")
        let now = fixedNow!
        let expiry = makeFutureExpiry(daysAfterNow: 60)
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 1000,
                barcode13: "6674577439187",
                expiryAt: expiry,
                balanceCheckedAt: now
            ),
            html: ""
        )

        let settings = SettingsRepository(defaults: defaults)
        settings.setExpiryNotification(true)
        let center = MockNotificationCenter(status: .authorized)
        center.setFailingIdentifiers(["expiry:\(voucher.id):30"])

        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )

        await scheduler.resync()

        XCTAssertEqual(center.pendingIdentifiers, ["expiry:\(voucher.id):7"])
        let savedKeys = settings.notifiedKeys()
        XCTAssertFalse(savedKeys.contains { $0.hasPrefix("\(voucher.id):30:") })
        XCTAssertTrue(savedKeys.contains { $0.hasPrefix("\(voucher.id):7:") })
    }

    @MainActor
    func testConcurrentResyncWaitsForLatestSync() async throws {
        let repo = try makeRepository()
        let voucher = try await repo.add(code9: "ABC123XYZ", memo: "夢庵")
        let now = fixedNow!
        try await repo.saveResult(
            id: voucher.id,
            result: VoucherResult(
                balance: 1000,
                barcode13: "6674577439187",
                expiryAt: makeFutureExpiry(daysAfterNow: 60),
                balanceCheckedAt: now
            ),
            html: ""
        )

        let settings = SettingsRepository(defaults: defaults)
        settings.setExpiryNotification(true)
        let center = MockNotificationCenter(status: .authorized)
        center.setAddDelayNanoseconds(200_000_000)

        let scheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings,
            center: center,
            nowProvider: { now }
        )

        let firstSync = Task { await scheduler.resync() }
        guard await waitUntil(description: "first resync started adding notifications", {
            center.addCallCount > 0
        }) else {
            firstSync.cancel()
            return
        }

        // 1つ目の resync 実行中に OFF にして 2つ目の resync を呼ぶ
        settings.setExpiryNotification(false)
        await scheduler.resync()
        XCTAssertTrue(center.pendingIdentifiers.isEmpty)

        await firstSync.value
        XCTAssertTrue(center.pendingIdentifiers.isEmpty)
    }
}
