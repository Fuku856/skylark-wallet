import Foundation

public struct DeleteVoucherUseCase: Sendable {
    private let repository: any VoucherRepositoryProtocol

    public init(repository: any VoucherRepositoryProtocol) {
        self.repository = repository
    }

    public func callAsFunction(id: String) async throws {
        try await repository.delete(id: id)
    }
}
