import Foundation

/// 予約予定の有効期限ローカル通知 1 件分。
public struct PlannedExpiryNotification: Equatable, Sendable {
    public let identifier: String
    public let voucherId: String
    public let thresholdDays: Int64
    public let fireAtMillis: Int64
    public let fireDateComponents: DateComponents
    public let title: String
    public let body: String

    public init(
        identifier: String,
        voucherId: String,
        thresholdDays: Int64,
        fireAtMillis: Int64,
        fireDateComponents: DateComponents,
        title: String,
        body: String
    ) {
        self.identifier = identifier
        self.voucherId = voucherId
        self.thresholdDays = thresholdDays
        self.fireAtMillis = fireAtMillis
        self.fireDateComponents = fireDateComponents
        self.title = title
        self.body = body
    }

    /// `SettingsRepository.notifiedKeys` に保存する正規化キー。
    var notifiedKey: String {
        ExpiryNotificationPlanner.notifiedKey(
            voucherId: voucherId,
            thresholdDays: thresholdDays,
            fireAtMillis: fireAtMillis
        )
    }
}

/// 通知プラン計算の結果。
public struct ExpiryNotificationPlan: Equatable, Sendable {
    public let notifications: [PlannedExpiryNotification]
    public let updatedNotifiedKeys: Set<String>

    public init(
        notifications: [PlannedExpiryNotification],
        updatedNotifiedKeys: Set<String>
    ) {
        self.notifications = notifications
        self.updatedNotifiedKeys = updatedNotifiedKeys
    }
}

/// 有効期限の 30 日前・7 日前（朝 9:00 JST）に発火するローカル通知を計算する純粋ロジック。
/// 通信や機密項目の復号は行わず、券のメモ・残高・有効期限だけを使う。
public enum ExpiryNotificationPlanner {
    public static let identifierPrefix = "expiry:"
    public static let notifyDays: [Int64] = [30, 7]
    public static let maxPendingRequests = 64
    public static let notifyHourJst = 9
    public static let tokyoTimeZone = TimeZone(identifier: "Asia/Tokyo")!

    private struct KeyId: Hashable {
        let voucherId: String
        let thresholdDays: Int64
    }

    private struct ParsedKey {
        let keyId: KeyId
        let fireAtMillis: Int64
    }

    private struct Candidate {
        let expiryAt: Int64
        let notification: PlannedExpiryNotification
    }

    private static var gregorianTokyo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyoTimeZone
        return calendar
    }

    public static func notificationIdentifier(voucherId: String, thresholdDays: Int64) -> String {
        "\(identifierPrefix)\(voucherId):\(thresholdDays)"
    }

    public static func notifiedKey(voucherId: String, thresholdDays: Int64, fireAtMillis: Int64) -> String {
        "\(voucherId):\(thresholdDays):\(fireAtMillis)"
    }

    /// 券一覧と既存の通知記録から、予約すべき通知（最大 64 件）と更新後の記録を返す。
    public static func plan(
        vouchers: [Voucher],
        notifiedKeys: Set<String>,
        now: Int64
    ) -> ExpiryNotificationPlan {
        let existingVoucherIds = Set(vouchers.map(\.id))

        // 既存キーのうち、現存する券のものだけをパースして保持する
        var existingByKey: [KeyId: Int64] = [:]
        for raw in notifiedKeys {
            guard let parsed = parseNotifiedKey(raw),
                  existingVoucherIds.contains(parsed.keyId.voucherId)
            else { continue }
            if let prev = existingByKey[parsed.keyId] {
                let prevFired = prev <= now
                let currFired = parsed.fireAtMillis <= now
                if prevFired && !currFired {
                    continue
                } else if currFired && !prevFired {
                    existingByKey[parsed.keyId] = parsed.fireAtMillis
                } else {
                    existingByKey[parsed.keyId] = max(prev, parsed.fireAtMillis)
                }
            } else {
                existingByKey[parsed.keyId] = parsed.fireAtMillis
            }
        }

        let sortedThresholdsAsc = notifyDays.sorted()
        var candidates: [Candidate] = []

        for voucher in vouchers {
            guard let expiryAt = voucher.expiryAt,
                  voucher.balance != 0,
                  expiryAt >= now
            else { continue }

            var standardFires: [Int64: Int64] = [:]
            for threshold in sortedThresholdsAsc {
                let earliest = expiryAt - threshold * Voucher.dayMillis
                standardFires[threshold] = nextNineAmJst(atOrAfterMillis: earliest)
            }

            // 1. 未来の標準通知
            for threshold in sortedThresholdsAsc {
                guard let standardFire = standardFires[threshold],
                      standardFire > now,
                      standardFire <= expiryAt
                else { continue }
                let keyId = KeyId(voucherId: voucher.id, thresholdDays: threshold)
                if let existingFire = existingByKey[keyId], existingFire <= now {
                    // 送信済み
                    continue
                }
                candidates.append(
                    Candidate(
                        expiryAt: expiryAt,
                        notification: makeNotification(
                            voucher: voucher,
                            expiryAt: expiryAt,
                            thresholdDays: threshold,
                            fireAtMillis: standardFire
                        )
                    )
                )
            }

            // 2. すでに標準発火時刻を過ぎたしきい値のうち、最小のものだけをキャッチアップ対象とする
            let pastThresholds = sortedThresholdsAsc.filter { threshold in
                guard let standardFire = standardFires[threshold] else { return false }
                return standardFire <= now
            }
            guard let minPastThreshold = pastThresholds.min() else { continue }

            let keyId = KeyId(voucherId: voucher.id, thresholdDays: minPastThreshold)
            let catchUpFire: Int64
            if let existingFire = existingByKey[keyId] {
                if existingFire <= now {
                    // 送信済み
                    continue
                }
                guard existingFire <= expiryAt else { continue }
                catchUpFire = existingFire
            } else {
                let nextFire = nextNineAmJst(atOrAfterMillis: now + 1)
                guard nextFire <= expiryAt else { continue }
                catchUpFire = nextFire
            }

            // より小さいしきい値の未来標準通知と発火時刻が重複・逆転しないこと
            let minSmallerFutureFire = sortedThresholdsAsc
                .filter { $0 < minPastThreshold }
                .compactMap { standardFires[$0] }
                .filter { $0 > now && $0 <= expiryAt }
                .min()
            if let minSmallerFutureFire, catchUpFire >= minSmallerFutureFire {
                continue
            }

            candidates.append(
                Candidate(
                    expiryAt: expiryAt,
                    notification: makeNotification(
                        voucher: voucher,
                        expiryAt: expiryAt,
                        thresholdDays: minPastThreshold,
                        fireAtMillis: catchUpFire
                    )
                )
            )
        }

        // 発火時刻が近い順 → 期限が近い順 → voucherId 昇順 → thresholdDays 昇順
        candidates.sort { lhs, rhs in
            if lhs.notification.fireAtMillis != rhs.notification.fireAtMillis {
                return lhs.notification.fireAtMillis < rhs.notification.fireAtMillis
            }
            if lhs.expiryAt != rhs.expiryAt {
                return lhs.expiryAt < rhs.expiryAt
            }
            if lhs.notification.voucherId != rhs.notification.voucherId {
                return lhs.notification.voucherId < rhs.notification.voucherId
            }
            return lhs.notification.thresholdDays < rhs.notification.thresholdDays
        }

        let selected = Array(candidates.prefix(maxPendingRequests)).map(\.notification)

        // 既に送信済み（fireAtMillis <= now）の現存券キー + 今回採用された予約キー
        var updatedKeys = Set<String>()
        for (keyId, fireAtMillis) in existingByKey where fireAtMillis <= now {
            updatedKeys.insert(
                notifiedKey(
                    voucherId: keyId.voucherId,
                    thresholdDays: keyId.thresholdDays,
                    fireAtMillis: fireAtMillis
                )
            )
        }
        for notification in selected {
            updatedKeys.insert(notification.notifiedKey)
        }

        return ExpiryNotificationPlan(
            notifications: selected,
            updatedNotifiedKeys: updatedKeys
        )
    }

    /// 通知 OFF 時に、未発火の記録だけを削除し発火済みの記録を残す。
    public static func prunePendingNotifiedKeys(_ notifiedKeys: Set<String>, now: Int64) -> Set<String> {
        var kept = Set<String>()
        for raw in notifiedKeys {
            guard let parsed = parseNotifiedKey(raw),
                  parsed.fireAtMillis <= now
            else { continue }
            kept.insert(
                notifiedKey(
                    voucherId: parsed.keyId.voucherId,
                    thresholdDays: parsed.keyId.thresholdDays,
                    fireAtMillis: parsed.fireAtMillis
                )
            )
        }
        return kept
    }

    /// 指定 Epoch Millis 以降（ちょうど 09:00:00.000 JST ならその時刻）の最初の 09:00:00 JST の Epoch Millis を返す。
    public static func nextNineAmJst(atOrAfterMillis millis: Int64) -> Int64 {
        let calendar = gregorianTokyo
        let date = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = notifyHourJst
        components.minute = 0
        components.second = 0

        guard let sameDayNine = calendar.date(from: components) else {
            return millis
        }
        let sameDayNineMillis = Int64((sameDayNine.timeIntervalSince1970 * 1000.0).rounded(.towardZero))
        if sameDayNineMillis >= millis {
            return sameDayNineMillis
        }
        guard let nextDayNine = calendar.date(byAdding: .day, value: 1, to: sameDayNine) else {
            return sameDayNineMillis + Voucher.dayMillis
        }
        return Int64((nextDayNine.timeIntervalSince1970 * 1000.0).rounded(.towardZero))
    }

    private static func dateComponentsJst(from millis: Int64) -> DateComponents {
        let calendar = gregorianTokyo
        let date = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        components.calendar = calendar
        components.timeZone = tokyoTimeZone
        return components
    }

    private static func makeNotification(
        voucher: Voucher,
        expiryAt: Int64,
        thresholdDays: Int64,
        fireAtMillis: Int64
    ) -> PlannedExpiryNotification {
        let days = Voucher.daysUntil(expiryAt: expiryAt, now: fireAtMillis)
        let title = "優待券の有効期限まであと\(days)日です"
        let trimmedMemo = voucher.memo.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedMemo.isEmpty ? "優待券" : trimmedMemo
        let balanceText = voucher.balance.map { "\(Format.yen($0))円" } ?? "残高未確認"
        let body = "\(name)（残高 \(balanceText)）"
        return PlannedExpiryNotification(
            identifier: notificationIdentifier(voucherId: voucher.id, thresholdDays: thresholdDays),
            voucherId: voucher.id,
            thresholdDays: thresholdDays,
            fireAtMillis: fireAtMillis,
            fireDateComponents: dateComponentsJst(from: fireAtMillis),
            title: title,
            body: body
        )
    }

    private static func parseNotifiedKey(_ raw: String) -> ParsedKey? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count >= 3,
           let fireAtMillis = Int64(parts[parts.count - 1]),
           let threshold = Int64(parts[parts.count - 2])
        {
            let voucherId = parts.dropLast(2).joined(separator: ":")
            guard !voucherId.isEmpty else { return nil }
            return ParsedKey(
                keyId: KeyId(voucherId: voucherId, thresholdDays: threshold),
                fireAtMillis: fireAtMillis
            )
        }
        // 2 要素の旧互換形式は送信済み（fireAtMillis = 0）として扱う
        if parts.count >= 2,
           let threshold = Int64(parts[parts.count - 1])
        {
            let voucherId = parts.dropLast(1).joined(separator: ":")
            guard !voucherId.isEmpty else { return nil }
            return ParsedKey(
                keyId: KeyId(voucherId: voucherId, thresholdDays: threshold),
                fireAtMillis: 0
            )
        }
        return nil
    }
}
