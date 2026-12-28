import Foundation
import Observation
import UserNotifications

public enum NotificationAuthorizationState: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
}

public protocol UserNotificationCenterProtocol: Sendable {
    func authorizationStatus() async -> NotificationAuthorizationState
    func requestAuthorization() async throws -> Bool
    func pendingNotificationIdentifiers() async -> [String]
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func add(_ request: UNNotificationRequest) async throws
}

public final class SystemUserNotificationCenter: UserNotificationCenterProtocol, @unchecked Sendable {
    private let center: UNUserNotificationCenter

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    public func authorizationStatus() async -> NotificationAuthorizationState {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .authorized
        case .denied:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }

    public func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    public func pendingNotificationIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    public func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}

/// フォアグラウンド受信時にもバナー・一覧・サウンドを表示する Delegate。
public final class ExpiryNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    public override init() {
        super.init()
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

/// 券の変更や設定状態に応じて `UNUserNotificationCenter` の有効期限通知を同期する。
@MainActor
@Observable
public final class ExpiryNotificationScheduler {
    private let repository: any VoucherRepositoryProtocol
    private let settingsRepository: SettingsRepository
    private let center: any UserNotificationCenterProtocol
    private let nowProvider: @Sendable () -> Int64

    public private(set) var authorizationState: NotificationAuthorizationState = .notDetermined

    private var observeTask: Task<Void, Never>?
    private var isSyncing = false
    private var needsResync = false
    private var syncWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        repository: any VoucherRepositoryProtocol,
        settingsRepository: SettingsRepository,
        center: any UserNotificationCenterProtocol = SystemUserNotificationCenter(),
        nowProvider: @escaping @Sendable () -> Int64 = { Voucher.currentTimeMillis() }
    ) {
        self.repository = repository
        self.settingsRepository = settingsRepository
        self.center = center
        self.nowProvider = nowProvider
    }

    public func startObserving() {
        guard observeTask == nil else { return }
        observeTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.repository.observeVouchers() {
                guard !Task.isCancelled else { break }
                await self.resync()
            }
        }
    }

    public func stopObserving() {
        observeTask?.cancel()
        observeTask = nil
    }

    public func refreshAuthorizationStatus() async {
        authorizationState = await center.authorizationStatus()
    }

    /// 通知設定の切り替えを行う。ON にしようとして権限が得られなかった場合は `false` を返す。
    public func setEnabled(_ enabled: Bool) async -> Bool {
        if !enabled {
            settingsRepository.setExpiryNotification(false)
            await resync()
            return true
        }

        var status = await center.authorizationStatus()
        if status == .notDetermined {
            do {
                let granted = try await center.requestAuthorization()
                status = granted ? await center.authorizationStatus() : .denied
                if granted && status == .notDetermined {
                    status = .authorized
                }
            } catch {
                DebugLog.error("notify", "requestAuthorization failed", error: error)
                status = .denied
            }
        }
        authorizationState = status

        guard status == .authorized else {
            settingsRepository.setExpiryNotification(false)
            await resync()
            return false
        }

        settingsRepository.setExpiryNotification(true)
        await resync()
        return true
    }

    /// 同時実行による競合を避けながら予約通知を最新化する。
    public func resync() async {
        if isSyncing {
            needsResync = true
            await withCheckedContinuation { continuation in
                syncWaiters.append(continuation)
            }
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            let waiters = syncWaiters
            syncWaiters.removeAll()
            waiters.forEach { $0.resume() }
        }

        repeat {
            needsResync = false
            await performResync()
        } while needsResync && !Task.isCancelled
    }

    private func performResync() async {
        let now = nowProvider()
        let status = await center.authorizationStatus()
        authorizationState = status

        let existingIds = await center.pendingNotificationIdentifiers()
            .filter { $0.hasPrefix(ExpiryNotificationPlanner.identifierPrefix) }

        guard settingsRepository.settings.expiryNotification, status == .authorized else {
            if !existingIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: existingIds)
            }
            let pruned = ExpiryNotificationPlanner.prunePendingNotifiedKeys(
                settingsRepository.notifiedKeys(),
                now: now
            )
            settingsRepository.setNotifiedKeys(pruned)
            DebugLog.log("notify", "expiry resync cleared count=\(existingIds.count)")
            return
        }

        let vouchers = await repository.getVouchers()
        let plan = ExpiryNotificationPlanner.plan(
            vouchers: vouchers,
            notifiedKeys: settingsRepository.notifiedKeys(),
            now: now
        )

        let plannedIds = Set(plan.notifications.map(\.identifier))
        let obsoleteIds = existingIds.filter { !plannedIds.contains($0) }
        if !obsoleteIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: obsoleteIds)
        }

        var updatedKeys = plan.updatedNotifiedKeys
        var scheduledCount = 0

        for item in plan.notifications {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(
                dateMatching: item.fireDateComponents,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: item.identifier,
                content: content,
                trigger: trigger
            )

            do {
                try await center.add(request)
                scheduledCount += 1
            } catch {
                updatedKeys.remove(item.notifiedKey)
                DebugLog.error("notify", "schedule failed id=\(item.voucherId)", error: error)
            }
        }

        settingsRepository.setNotifiedKeys(updatedKeys)
        DebugLog.log("notify", "expiry resync vouchers=\(vouchers.count) scheduled=\(scheduledCount)")
    }
}
