import Foundation
import Observation

/// 照会の状態を管理する（Android 版 RefreshViewModel.kt と同一状態機械）。
///
/// 状態遷移: loadingPage -> awaitingCheck -> (チェック完了で自動送信) submitting -> saving ->
/// (成功 -> waitingNext -> 次の券 / 認証失敗 -> loadingPage で開き直す / エラー -> 終了)
@MainActor
@Observable
public final class RefreshViewModel {
    public enum Phase: Equatable, Sendable {
        case loadingPage
        case awaitingCheck
        case submitting
        case saving
        case waitingNext
    }

    public struct Progress: Equatable, Sendable {
        public let current: Int
        public let total: Int

        public init(current: Int, total: Int) {
            self.current = current
            self.total = total
        }
    }

    public struct ActiveState: Equatable, Sendable {
        public let target: Voucher
        public var phase: Phase
        public let progress: Progress?
        public let loadKey: Int
        public let retrying: Bool
        public let retryMessage: String?

        public init(
            target: Voucher,
            phase: Phase,
            progress: Progress?,
            loadKey: Int,
            retrying: Bool = false,
            retryMessage: String? = nil
        ) {
            self.target = target
            self.phase = phase
            self.progress = progress
            self.loadKey = loadKey
            self.retrying = retrying
            self.retryMessage = retryMessage
        }
    }

    public enum PageProblem: Equatable, Sendable {
        case network
        case maintenance
        case rateLimited
        case unexpected
    }

    public enum Event: Equatable, Sendable {
        case updated(voucher: Voucher, balance: Int)
        case batchFinished(succeeded: Int, total: Int)
        case failed(
            message: String,
            detail: String? = nil,
            canRetry: Bool = false,
            batchProgress: (succeeded: Int, total: Int)? = nil
        )
        case openOfficial(voucherId: String)
        case termsRequired

        public static func == (lhs: Event, rhs: Event) -> Bool {
            switch (lhs, rhs) {
            case let (.updated(lv, lb), .updated(rv, rb)):
                return lv == rv && lb == rb
            case let (.batchFinished(ls, lt), .batchFinished(rs, rt)):
                return ls == rs && lt == rt
            case let (.failed(lm, ld, lr, lb), .failed(rm, rd, rr, rb)):
                return lm == rm && ld == rd && lr == rr && lb?.succeeded == rb?.succeeded && lb?.total == rb?.total
            case let (.openOfficial(l), .openOfficial(r)):
                return l == r
            case (.termsRequired, .termsRequired):
                return true
            default:
                return false
            }
        }
    }

    private enum Mode {
        case single
        case batch
        case official
    }

    private struct RetryPoint {
        let mode: Mode
        let queue: [Voucher]
        let index: Int
        let succeeded: Int
    }

    /// 一括更新で、送信してから次の券の入力画面を開くまでの最短の間隔（5秒）。
    nonisolated public static let batchIntervalNanoseconds: UInt64 = 5_000_000_000

    public private(set) var activeState: ActiveState?
    public private(set) var pendingEvents: [Event] = []
    public var latestEvent: Event? { pendingEvents.first }
    public private(set) var termsAgreed: Bool = false

    public var isActive: Bool { activeState != nil }

    private let repository: any VoucherRepositoryProtocol
    private let saveLookupResult: SaveLookupResultUseCase
    private let isTermsAgreedProvider: @MainActor () -> Bool
    private let intervalNanoseconds: UInt64

    private var task: Task<Void, Never>?
    private var startingTask: Task<Void, Never>?
    private var mode: Mode = .single
    private var queue: [Voucher] = []
    private var index = 0
    private var succeeded = 0
    private var loadKey = 0
    private var retryPoint: RetryPoint?

    public init(
        repository: any VoucherRepositoryProtocol,
        saveLookupResult: SaveLookupResultUseCase,
        isTermsAgreed: @escaping @MainActor () -> Bool,
        intervalNanoseconds: UInt64 = RefreshViewModel.batchIntervalNanoseconds
    ) {
        self.repository = repository
        self.saveLookupResult = saveLookupResult
        self.isTermsAgreedProvider = isTermsAgreed
        self.intervalNanoseconds = intervalNanoseconds
    }

    private var isBusy: Bool { isActive || startingTask != nil }

    public func consumeEvent() {
        if !pendingEvents.isEmpty {
            pendingEvents.removeFirst()
        }
    }

    private func emit(_ event: Event) {
        pendingEvents.append(event)
    }

    public func refreshOne(voucherId: String, official: Bool = false) {
        guard !isBusy else { return }
        startingTask = Task { [weak self] in
            guard let self else { return }
            defer { self.startingTask = nil }
            guard let voucher = await self.repository.getVoucher(id: voucherId) else { return }
            self.begin(mode: official ? .official : .single, queue: [voucher], startIndex: 0)
        }
    }

    @discardableResult
    public func refreshVouchers(voucherIds: [String]) -> Bool {
        guard !isBusy, !voucherIds.isEmpty else { return false }
        startingTask = Task { [weak self] in
            guard let self else { return }
            defer { self.startingTask = nil }
            var targets: [Voucher] = []
            for id in voucherIds {
                if let v = await self.repository.getVoucher(id: id) {
                    targets.append(v)
                }
            }
            guard !targets.isEmpty else { return }
            self.begin(mode: targets.count == 1 ? .single : .batch, queue: targets, startIndex: 0)
        }
        return true
    }

    public func refreshAll() {
        guard !isBusy else { return }
        startingTask = Task { [weak self] in
            guard let self else { return }
            defer { self.startingTask = nil }
            let now = Voucher.currentTimeMillis()
            let targets = await self.repository.getVouchers()
                .filter { $0.isRefreshTarget(now: now) }
                .sorted(by: Voucher.expiryOrder)
            guard !targets.isEmpty else {
                self.emit(.failed(message: "更新できる優待券がありません"))
                return
            }
            self.begin(mode: .batch, queue: targets, startIndex: 0)
        }
    }

    public func retry() {
        guard let point = retryPoint, !isBusy else { return }
        begin(mode: point.mode, queue: point.queue, startIndex: point.index, startSucceeded: point.succeeded)
    }

    private func begin(mode newMode: Mode, queue newQueue: [Voucher], startIndex: Int, startSucceeded: Int = 0) {
        guard isTermsAgreedProvider() else {
            emit(.termsRequired)
            return
        }
        termsAgreed = true
        retryPoint = nil
        DebugLog.log("lookup", "start targets=\(newQueue.count)")
        task?.cancel()
        mode = newMode
        queue = newQueue
        index = startIndex
        succeeded = startSucceeded
        startCurrent()
    }

    private func currentProgress() -> Progress? {
        mode == .batch ? Progress(current: index + 1, total: queue.count) : nil
    }

    private func startCurrent(retrying: Bool = false, retryMessage: String? = nil) {
        guard index < queue.count else {
            finish(notify: false)
            return
        }
        loadKey += 1
        activeState = ActiveState(
            target: queue[index],
            phase: .loadingPage,
            progress: currentProgress(),
            loadKey: loadKey,
            retrying: retrying,
            retryMessage: retryMessage
        )
    }

    private func updatePhase(from allowed: Set<Phase>, to newPhase: Phase) {
        guard var current = activeState, allowed.contains(current.phase) else { return }
        current.phase = newPhase
        activeState = current
    }

    public func onInputReady() {
        DebugLog.log("lookup", "input ready")
        updatePhase(from: [.loadingPage, .submitting], to: .awaitingCheck)
    }

    public func onSubmitting() {
        DebugLog.log("lookup", "check completed, submitting")
        updatePhase(from: [.loadingPage, .awaitingCheck], to: .submitting)
    }

    public func onResultPage(html: String, url: String, cookie: String?) {
        guard var current = activeState, current.phase == .submitting else { return }
        let target = current.target
        current.phase = .saving
        activeState = current
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await self.saveLookupResult(
                    voucher: target,
                    html: html,
                    pageUrl: url,
                    cookie: cookie
                )
                guard !Task.isCancelled else { return }
                await self.handleOutcome(target: target, outcome: outcome)
            } catch is CancellationError {
                return
            } catch {
                DebugLog.error("lookup", "save failed", error: error)
                self.emit(.failed(message: "照会に失敗しました。", batchProgress: self.batchProgress()))
                self.finish(notify: false)
            }
        }
    }

    private func handleOutcome(target: Voucher, outcome: LookupOutcome) async {
        switch outcome {
        case let .success(result, _):
            DebugLog.log("lookup", "outcome=success")
            succeeded += 1
            switch mode {
            case .batch:
                break
            case .single:
                emit(.updated(voucher: target, balance: result.balance))
            case .official:
                emit(.updated(voucher: target, balance: result.balance))
                emit(.openOfficial(voucherId: target.id))
            }
            await next(afterSubmit: true)

        case let .captchaMismatch(message):
            DebugLog.log("lookup", "outcome=check_rejected")
            updatePhase(from: [.saving], to: .waitingNext)
            try? await Task.sleep(nanoseconds: intervalNanoseconds)
            guard !Task.isCancelled else { return }
            startCurrent(retrying: true, retryMessage: message)

        case let .invalidCode(message):
            DebugLog.log("lookup", "outcome=invalid_code")
            emit(.failed(message: "ご優待番号が無効です。", detail: message))
            if mode == .batch {
                await next(afterSubmit: true)
            } else {
                finish(notify: false)
            }

        case .suspended:
            DebugLog.log("lookup", "outcome=suspended")
            emit(.failed(message: "サイトがこのご優待番号の取り扱いを一時停止しています。券に表示したサイトの案内をご確認ください。"))
            if mode == .batch {
                await next(afterSubmit: true)
            } else {
                finish(notify: false)
            }

        case .maintenance:
            DebugLog.log("lookup", "outcome=maintenance")
            emit(.failed(message: "サイトがメンテナンス中です。時間をおいてお試しください。", batchProgress: batchProgress()))
            finish(notify: false)

        case .parseFailure:
            DebugLog.log("lookup", "outcome=parse_failure")
            emit(.failed(message: "結果を読み取れませんでした。サイトの仕様が変わった可能性があります。", batchProgress: batchProgress()))
            finish(notify: false)
        }
    }

    public func onPageProblem(_ problem: PageProblem) {
        guard isActive else { return }
        DebugLog.log("lookup", "page problem=\(problem)")
        task?.cancel()
        let progress = batchProgress()
        switch problem {
        case .network:
            retryPoint = RetryPoint(mode: mode, queue: queue, index: index, succeeded: succeeded)
            emit(.failed(
                message: "通信できませんでした。電波の状態を確認してください。",
                canRetry: true,
                batchProgress: progress
            ))
        case .maintenance:
            emit(.failed(
                message: "サイトがメンテナンス中です。時間をおいてお試しください。",
                batchProgress: progress
            ))
        case .rateLimited:
            emit(.failed(
                message: "アクセスが一時的に制限されています。しばらく時間を置いてお試しください。",
                batchProgress: progress
            ))
        case .unexpected:
            emit(.failed(
                message: "結果を読み取れませんでした。サイトの仕様が変わった可能性があります。",
                batchProgress: progress
            ))
        }
        finish(notify: false)
    }

    /// 一括更新で今の券を飛ばして次へ進む。保存中・待機中は無視する。
    public func skip() {
        guard let current = activeState, current.phase != .saving, current.phase != .waitingNext else { return }
        task?.cancel()
        task = Task { [weak self] in
            await self?.next(afterSubmit: false)
        }
    }

    /// 照会を中止する。
    public func cancel() {
        startingTask?.cancel()
        startingTask = nil
        guard isActive else { return }
        task?.cancel()
        finish(notify: mode == .batch && succeeded > 0)
    }

    private func next(afterSubmit: Bool) async {
        if afterSubmit && index + 1 < queue.count {
            updatePhase(from: [.saving], to: .waitingNext)
            try? await Task.sleep(nanoseconds: intervalNanoseconds)
            guard !Task.isCancelled else { return }
        }
        index += 1
        if index >= queue.count {
            finish(notify: mode == .batch)
        } else {
            startCurrent()
        }
    }

    private func finish(notify: Bool) {
        if notify {
            emit(.batchFinished(succeeded: succeeded, total: queue.count))
        }
        activeState = nil
        queue = []
        task = nil
    }

    private func batchProgress() -> (succeeded: Int, total: Int)? {
        (mode == .batch && succeeded > 0) ? (succeeded, queue.count) : nil
    }
}
