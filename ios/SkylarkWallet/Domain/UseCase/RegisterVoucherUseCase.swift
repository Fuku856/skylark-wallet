import Foundation

public struct RegisterVoucherUseCase: Sendable {
    public enum Result: Equatable, Sendable {
        case registered(Voucher)
        case invalidFormat
        case duplicate(existing: Voucher)
    }

    private let repository: any VoucherRepositoryProtocol

    public init(repository: any VoucherRepositoryProtocol) {
        self.repository = repository
    }

    public func callAsFunction(rawCode: String, memo: String) async throws -> Result {
        let code = CodeNormalizer.normalize(rawCode)
        guard CodeNormalizer.isValid(code) else { return .invalidFormat }
        if let existing = await repository.findByCode(code) {
            return .duplicate(existing: existing)
        }
        let voucher = try await repository.add(code9: code, memo: MemoNormalizer.normalize(memo))
        return .registered(voucher)
    }
}
