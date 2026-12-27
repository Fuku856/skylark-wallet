import Foundation
import Observation

/// URL スキーム／複数貼り付けテキストと、一括登録シートの状態（Android 版 BatchImportViewModel.kt 準拠）。
/// ご優待番号を含むため永続化しない（メモリ内のみ）。
@MainActor
@Observable
public final class BatchImportViewModel {
    public static let maxBatch = 100

    public struct Preview: Equatable, Sendable {
        public let candidates: [String]
        public let duplicateCount: Int
        public let omittedCount: Int
        public var selected: Set<String>
        public var memo: String
        public var registering: Bool
        public var failed: Bool

        public init(
            candidates: [String],
            duplicateCount: Int,
            omittedCount: Int = 0,
            selected: Set<String>? = nil,
            memo: String = "",
            registering: Bool = false,
            failed: Bool = false
        ) {
            self.candidates = candidates
            self.duplicateCount = duplicateCount
            self.omittedCount = omittedCount
            self.selected = selected ?? Set(candidates)
            self.memo = memo
            self.registering = registering
            self.failed = failed
        }
    }

    public struct Registered: Equatable, Sendable {
        public let voucherIds: [String]
        public let skippedDuplicate: Int
        public let startRefresh: Bool

        public init(voucherIds: [String], skippedDuplicate: Int, startRefresh: Bool) {
            self.voucherIds = voucherIds
            self.skippedDuplicate = skippedDuplicate
            self.startRefresh = startRefresh
        }
    }

    /// まだ処理していない共有テキスト（ロック解除・規約確認後に処理される）。
    public var sharedText: String?

    /// 一括登録シートで確認中の内容。nil ならシートを出さない。
    public var preview: Preview?

    /// 完了した登録結果キュー。
    public private(set) var registeredEvents: [Registered] = []

    private let registerVouchers: RegisterVouchersUseCase
    private var registerTask: Task<Void, Never>?

    public init(registerVouchers: RegisterVouchersUseCase) {
        self.registerVouchers = registerVouchers
    }

    public func consumeRegisteredEvent() -> Registered? {
        guard !registeredEvents.isEmpty else { return nil }
        return registeredEvents.removeFirst()
    }

    /// 候補があれば一括登録シートを開く。結果は候補が無かったときの案内のために返す。
    @discardableResult
    public func open(rawText: String, memo: String = "") async -> Preview {
        let extracted = CodeExtractor.extract(rawText)
        await registerTask?.value
        let classified = await registerVouchers.classify(rawCodes: extracted, limit: Self.maxBatch)
        let opened = Preview(
            candidates: classified.candidates,
            duplicateCount: classified.duplicateCount,
            omittedCount: classified.omittedCount,
            memo: memo
        )
        if !opened.candidates.isEmpty {
            preview = opened
        }
        return opened
    }

    public func select(_ selected: Set<String>) {
        guard preview != nil else { return }
        preview?.selected = selected
    }

    public func updateMemo(_ memo: String) {
        guard preview != nil else { return }
        preview?.memo = MemoNormalizer.sanitizeInput(memo)
    }

    /// 登録中は閉じない（終わると自動で閉じる）。
    public func close() {
        if preview?.registering != true {
            preview = nil
        }
    }

    public func register(startRefresh: Bool) {
        guard let target = preview, !target.registering, !target.selected.isEmpty else { return }
        preview?.registering = true
        preview?.failed = false
        let chosen = target.candidates.filter { target.selected.contains($0) }
        let memo = target.memo

        registerTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.registerVouchers(codes: chosen, memo: memo)
                self.preview = nil
                self.registeredEvents.append(
                    Registered(
                        voucherIds: result.registered.map(\.id),
                        skippedDuplicate: result.skippedDuplicate,
                        startRefresh: startRefresh
                    )
                )
            } catch {
                DebugLog.error("voucher", "batch register failed", error: error)
                var retryState = target
                retryState.registering = false
                retryState.failed = true
                self.preview = retryState
            }
        }
    }
}
