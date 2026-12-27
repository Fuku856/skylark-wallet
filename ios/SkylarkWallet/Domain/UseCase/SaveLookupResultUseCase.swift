import Foundation

/// 送信後に WKWebView で表示された結果ページを解析し、結果に応じて券を更新する。
public struct SaveLookupResultUseCase: Sendable {
    private let repository: any VoucherRepositoryProtocol
    private let inliner: BarcodeImageInliner

    public init(
        repository: any VoucherRepositoryProtocol,
        inliner: BarcodeImageInliner = BarcodeImageInliner()
    ) {
        self.repository = repository
        self.inliner = inliner
    }

    public func callAsFunction(
        voucher: Voucher,
        html: String,
        pageUrl: String,
        cookie: String?
    ) async throws -> LookupOutcome {
        let parsed = ResultParser.parse(html)
        let outcome: LookupOutcome
        switch parsed {
        case let .success(result):
            DebugLog.log("lookup", "result \(ResultParser.selectorReport(html))")
            let inlined: String
            if let url = URL(string: pageUrl) {
                inlined = await inliner.inline(html: html, pageUrl: url, cookie: cookie)
            } else {
                inlined = html
            }
            outcome = .success(result: result, html: inlined)
        case let .captchaMismatch(message):
            outcome = .captchaMismatch(message: message)
        case let .invalidCode(message):
            outcome = .invalidCode(message: message)
        case let .suspended(message):
            outcome = .suspended(message: message)
        case .maintenance:
            outcome = .maintenance
        case .unknown:
            outcome = .parseFailure
        }

        switch outcome {
        case let .success(result, inlinedHtml):
            try await repository.saveResult(id: voucher.id, result: result, html: inlinedHtml)
        case let .invalidCode(message):
            try await repository.markError(id: voucher.id, message: message ?? "")
        case let .suspended(message):
            try await repository.markError(id: voucher.id, message: message)
        default:
            break
        }
        return outcome
    }
}
