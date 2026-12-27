import Foundation

/// 複数のご優待番号を重複除外して一括登録するユースケース。
public struct RegisterVouchersUseCase: Sendable {
    public struct Classification: Equatable, Sendable {
        public let candidates: [String]
        public let duplicateCount: Int
        /// 上限を超えたため candidates に入れなかった件数。
        public let omittedCount: Int

        public init(candidates: [String], duplicateCount: Int, omittedCount: Int = 0) {
            self.candidates = candidates
            self.duplicateCount = duplicateCount
            self.omittedCount = omittedCount
        }
    }

    public struct BatchResult: Equatable, Sendable {
        public let registered: [Voucher]
        public let skippedDuplicate: Int

        public init(registered: [Voucher], skippedDuplicate: Int) {
            self.registered = registered
            self.skippedDuplicate = skippedDuplicate
        }
    }

    private let repository: any VoucherRepositoryProtocol

    public init(repository: any VoucherRepositoryProtocol) {
        self.repository = repository
    }

    /// 登録済みを除き、残りを先頭から limit 件まで候補にする。
    public func classify(rawCodes: [String], limit: Int = .max) async -> Classification {
        var seen = Set<String>()
        var normalized: [String] = []
        for raw in rawCodes {
            let code = CodeNormalizer.normalize(raw)
            if CodeNormalizer.isValid(code) && seen.insert(code).inserted {
                normalized.append(code)
            }
        }
        guard !normalized.isEmpty else {
            return Classification(candidates: [], duplicateCount: 0)
        }
        let existing = Set(await repository.getVouchers().map(\.code9))
        var candidates: [String] = []
        var duplicateCount = 0
        for code in normalized {
            if existing.contains(code) {
                duplicateCount += 1
            } else {
                candidates.append(code)
            }
        }
        let limited = limit < candidates.count ? Array(candidates.prefix(limit)) : candidates
        let omitted = max(0, candidates.count - limit)
        return Classification(candidates: limited, duplicateCount: duplicateCount, omittedCount: omitted)
    }

    public func callAsFunction(codes: [String], memo: String) async throws -> BatchResult {
        let classified = await classify(rawCodes: codes)
        let registered: [Voucher]
        if !classified.candidates.isEmpty {
            registered = try await repository.addAll(
                codes: classified.candidates,
                memo: MemoNormalizer.normalize(memo)
            )
        } else {
            registered = []
        }
        return BatchResult(registered: registered, skippedDuplicate: classified.duplicateCount)
    }
}
