@testable import SkylarkWallet
import XCTest

final class ExpiryNotificationPlannerTests: XCTestCase {
    private var gregorianTokyo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ExpiryNotificationPlanner.tokyoTimeZone
        return calendar
    }

    private func jstMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int = 0,
        second: Int = 0,
        millisecond: Int = 0
    ) -> Int64 {
        let components = DateComponents(
            calendar: gregorianTokyo,
            timeZone: ExpiryNotificationPlanner.tokyoTimeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        let date = gregorianTokyo.date(from: components)!
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded(.towardZero)) + Int64(millisecond)
    }

    private func makeVoucher(
        id: String,
        balance: Int? = 1000,
        expiryAt: Int64?,
        memo: String = "テスト券"
    ) -> Voucher {
        Voucher(
            id: id,
            code9: "ABC123XYZ",
            balance: balance,
            expiryAt: expiryAt,
            memo: memo,
            createdAt: 1_000
        )
    }

    func testPlansThirtyAndSevenDayNotificationsAtNineAmJst() {
        let now = jstMillis(year: 2027, month: 1, day: 30, hour: 12)
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let voucher = makeVoucher(id: "v1", balance: 1500, expiryAt: expiry, memo: "ガスト用")

        let plan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: now)

        XCTAssertEqual(plan.notifications.count, 2)

        let first = plan.notifications[0]
        XCTAssertEqual(first.identifier, "expiry:v1:30")
        XCTAssertEqual(first.thresholdDays, 30)
        XCTAssertEqual(first.fireAtMillis, jstMillis(year: 2027, month: 3, day: 2, hour: 9))
        XCTAssertEqual(Voucher.daysUntil(expiryAt: expiry, now: first.fireAtMillis), 30)
        XCTAssertEqual(first.fireDateComponents.year, 2027)
        XCTAssertEqual(first.fireDateComponents.month, 3)
        XCTAssertEqual(first.fireDateComponents.day, 2)
        XCTAssertEqual(first.fireDateComponents.hour, 9)
        XCTAssertEqual(first.fireDateComponents.minute, 0)
        XCTAssertEqual(first.fireDateComponents.second, 0)
        XCTAssertEqual(first.title, "優待券の有効期限まであと30日です")
        XCTAssertEqual(first.body, "ガスト用（残高 1,500円）")

        let second = plan.notifications[1]
        XCTAssertEqual(second.identifier, "expiry:v1:7")
        XCTAssertEqual(second.thresholdDays, 7)
        XCTAssertEqual(second.fireAtMillis, jstMillis(year: 2027, month: 3, day: 25, hour: 9))
        XCTAssertEqual(Voucher.daysUntil(expiryAt: expiry, now: second.fireAtMillis), 7)
        XCTAssertEqual(second.title, "優待券の有効期限まであと7日です")
        XCTAssertEqual(second.body, "ガスト用（残高 1,500円）")
    }

    func testSkipsUsedExpiredAndNoExpiryVouchers() {
        let now = jstMillis(year: 2027, month: 1, day: 1, hour: 12)
        let futureExpiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let used = makeVoucher(id: "used", balance: 0, expiryAt: futureExpiry)
        let expired = makeVoucher(id: "expired", balance: 1000, expiryAt: now - 1)
        let noExpiry = makeVoucher(id: "noexpiry", balance: 1000, expiryAt: nil)
        let unknownBalance = makeVoucher(id: "unknown", balance: nil, expiryAt: futureExpiry, memo: "未照会")

        let plan = ExpiryNotificationPlanner.plan(
            vouchers: [used, expired, noExpiry, unknownBalance],
            notifiedKeys: [],
            now: now
        )

        XCTAssertEqual(plan.notifications.count, 2)
        XCTAssertTrue(plan.notifications.allSatisfy { $0.voucherId == "unknown" })
        XCTAssertEqual(plan.notifications[0].body, "未照会（残高 残高未確認）")
    }

    func testBlankMemoUsesDefaultVoucherName() {
        let now = jstMillis(year: 2027, month: 1, day: 1, hour: 12)
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let emptyMemo = makeVoucher(id: "v1", balance: 500, expiryAt: expiry, memo: "")
        let spacesMemo = makeVoucher(id: "v2", balance: 500, expiryAt: expiry, memo: "   \n")

        let plan = ExpiryNotificationPlanner.plan(
            vouchers: [emptyMemo, spacesMemo],
            notifiedKeys: [],
            now: now
        )

        XCTAssertEqual(plan.notifications.count, 4)
        for item in plan.notifications {
            XCTAssertEqual(item.body, "優待券（残高 500円）")
        }
    }

    func testCatchUpSchedulesNextNineAmJstOnlyOnceForPastThreshold() {
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let registerTime = jstMillis(year: 2027, month: 3, day: 11, hour: 15)
        let voucher = makeVoucher(id: "v1", balance: 2000, expiryAt: expiry, memo: "バーミヤン")

        let firstPlan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: registerTime)
        XCTAssertEqual(firstPlan.notifications.count, 2)

        let catchUp = firstPlan.notifications[0]
        let expectedCatchUp = jstMillis(year: 2027, month: 3, day: 12, hour: 9)
        XCTAssertEqual(catchUp.thresholdDays, 30)
        XCTAssertEqual(catchUp.fireAtMillis, expectedCatchUp)
        XCTAssertEqual(catchUp.title, "優待券の有効期限まであと20日です")

        // メモ変更等で発火前に再計画しても、同じキャッチアップ時刻が維持されること
        let beforeCatchUp = jstMillis(year: 2027, month: 3, day: 11, hour: 20)
        let updatedMemo = makeVoucher(id: "v1", balance: 2000, expiryAt: expiry, memo: "更新後")
        let beforeFirePlan = ExpiryNotificationPlanner.plan(
            vouchers: [updatedMemo],
            notifiedKeys: firstPlan.updatedNotifiedKeys,
            now: beforeCatchUp
        )
        XCTAssertEqual(beforeFirePlan.notifications[0].fireAtMillis, expectedCatchUp)
        XCTAssertEqual(beforeFirePlan.notifications[0].body, "更新後（残高 2,000円）")

        // キャッチアップ時刻経過後の再計画では、30日しきい値が再予約されないこと
        let afterCatchUp = jstMillis(year: 2027, month: 3, day: 12, hour: 10)
        let secondPlan = ExpiryNotificationPlanner.plan(
            vouchers: [voucher],
            notifiedKeys: firstPlan.updatedNotifiedKeys,
            now: afterCatchUp
        )
        XCTAssertEqual(secondPlan.notifications.count, 1)
        XCTAssertEqual(secondPlan.notifications[0].thresholdDays, 7)
    }

    func testCatchUpSelectsSmallestPastThresholdOnly() {
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let now = jstMillis(year: 2027, month: 3, day: 27, hour: 14)
        let voucher = makeVoucher(id: "v1", balance: 1000, expiryAt: expiry)

        let plan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: now)

        XCTAssertEqual(plan.notifications.count, 1)
        XCTAssertEqual(plan.notifications[0].thresholdDays, 7)
        XCTAssertEqual(plan.notifications[0].fireAtMillis, jstMillis(year: 2027, month: 3, day: 28, hour: 9))
        XCTAssertEqual(plan.notifications[0].title, "優待券の有効期限まであと4日です")
    }

    func testDoesNotRescheduleAfterStandardNotificationFired() {
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let voucher = makeVoucher(id: "v1", balance: 1000, expiryAt: expiry)

        let initialNow = jstMillis(year: 2027, month: 1, day: 30, hour: 12)
        let initialPlan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: initialNow)
        XCTAssertEqual(initialPlan.notifications.count, 2)

        let afterThirtyFired = jstMillis(year: 2027, month: 3, day: 2, hour: 10)
        let afterPlan = ExpiryNotificationPlanner.plan(
            vouchers: [voucher],
            notifiedKeys: initialPlan.updatedNotifiedKeys,
            now: afterThirtyFired
        )

        XCTAssertEqual(afterPlan.notifications.count, 1)
        XCTAssertEqual(afterPlan.notifications[0].thresholdDays, 7)
    }

    func testCapsPendingNotificationsAtSixtyFourInChronologicalOrder() {
        let now = jstMillis(year: 2027, month: 1, day: 1, hour: 12)
        var vouchers: [Voucher] = []
        for i in 0..<50 {
            let expiry = jstMillis(year: 2027, month: 3, day: 1, hour: 23, minute: 59, second: 59, millisecond: 999)
                + Int64(i) * Voucher.dayMillis
            vouchers.append(makeVoucher(id: String(format: "v%02d", i), balance: 1000, expiryAt: expiry))
        }

        let plan = ExpiryNotificationPlanner.plan(vouchers: vouchers, notifiedKeys: [], now: now)

        XCTAssertEqual(plan.notifications.count, 64)
        for index in 1..<plan.notifications.count {
            XCTAssertLessThanOrEqual(
                plan.notifications[index - 1].fireAtMillis,
                plan.notifications[index].fireAtMillis
            )
        }
        // 最も早い券の通知が含まれていること
        XCTAssertEqual(plan.notifications.first?.voucherId, "v00")
        XCTAssertEqual(plan.notifications.first?.thresholdDays, 30)
        XCTAssertEqual(plan.updatedNotifiedKeys.count, 64)
    }

    func testPrunesDeletedVoucherNotifiedKeys() {
        let now = jstMillis(year: 2027, month: 3, day: 10, hour: 12)
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let active = makeVoucher(id: "alive", balance: 1000, expiryAt: expiry)
        let firedKey = ExpiryNotificationPlanner.notifiedKey(
            voucherId: "alive",
            thresholdDays: 30,
            fireAtMillis: jstMillis(year: 2027, month: 3, day: 2, hour: 9)
        )
        let deletedKey = ExpiryNotificationPlanner.notifiedKey(
            voucherId: "deleted",
            thresholdDays: 30,
            fireAtMillis: jstMillis(year: 2027, month: 3, day: 2, hour: 9)
        )

        let plan = ExpiryNotificationPlanner.plan(
            vouchers: [active],
            notifiedKeys: [firedKey, deletedKey],
            now: now
        )

        XCTAssertTrue(plan.updatedNotifiedKeys.contains(firedKey))
        XCTAssertFalse(plan.updatedNotifiedKeys.contains(deletedKey))
    }

    func testPrunePendingNotifiedKeysKeepsOnlyFiredKeys() {
        let now = jstMillis(year: 2027, month: 3, day: 10, hour: 12)
        let fired = ExpiryNotificationPlanner.notifiedKey(
            voucherId: "v1",
            thresholdDays: 30,
            fireAtMillis: now - 1000
        )
        let pending = ExpiryNotificationPlanner.notifiedKey(
            voucherId: "v1",
            thresholdDays: 7,
            fireAtMillis: now + 1000
        )
        let legacyFired = "v2:30"

        let pruned = ExpiryNotificationPlanner.prunePendingNotifiedKeys(
            [fired, pending, legacyFired],
            now: now
        )

        XCTAssertTrue(pruned.contains(fired))
        XCTAssertFalse(pruned.contains(pending))
        XCTAssertTrue(pruned.contains("v2:30:0"))
    }

    func testCatchUpSkippedWhenCollidingWithSmallerThreshold() {
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let now = jstMillis(year: 2027, month: 3, day: 24, hour: 14)
        let voucher = makeVoucher(id: "v1", balance: 1000, expiryAt: expiry)

        let plan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: now)

        XCTAssertEqual(plan.notifications.count, 1)
        XCTAssertEqual(plan.notifications[0].thresholdDays, 7)
        XCTAssertEqual(plan.notifications[0].fireAtMillis, jstMillis(year: 2027, month: 3, day: 25, hour: 9))
        XCTAssertEqual(plan.notifications[0].title, "優待券の有効期限まであと7日です")
    }

    func testSameDayBeforeAndAfterNineAmJst() {
        let expiry = jstMillis(year: 2027, month: 3, day: 31, hour: 23, minute: 59, second: 59, millisecond: 999)
        let voucher = makeVoucher(id: "v1", balance: 1000, expiryAt: expiry)

        let morning = jstMillis(year: 2027, month: 3, day: 31, hour: 7)
        let morningPlan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: morning)
        XCTAssertEqual(morningPlan.notifications.count, 1)
        XCTAssertEqual(morningPlan.notifications[0].thresholdDays, 7)
        XCTAssertEqual(morningPlan.notifications[0].fireAtMillis, jstMillis(year: 2027, month: 3, day: 31, hour: 9))

        let afterNine = jstMillis(year: 2027, month: 3, day: 31, hour: 10)
        let afterNinePlan = ExpiryNotificationPlanner.plan(vouchers: [voucher], notifiedKeys: [], now: afterNine)
        XCTAssertTrue(afterNinePlan.notifications.isEmpty)
    }
}
