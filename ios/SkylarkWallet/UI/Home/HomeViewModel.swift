import Foundation
import Observation

public struct HomeUiState: Equatable, Sendable {
    public let loading: Bool
    public let active: [Voucher]
    public let used: [Voucher]
    public let total: Int
    public let expiringSoonTotal: Int
    public let expiringSoonCount: Int
    public let lastUpdatedAt: Int64?
    public let now: Int64
    public let unreadable: Int
    public let hasBarcode: Bool

    public init(
        loading: Bool = true,
        active: [Voucher] = [],
        used: [Voucher] = [],
        total: Int = 0,
        expiringSoonTotal: Int = 0,
        expiringSoonCount: Int = 0,
        lastUpdatedAt: Int64? = nil,
        now: Int64 = Voucher.currentTimeMillis(),
        unreadable: Int = 0,
        hasBarcode: Bool = false
    ) {
        self.loading = loading
        self.active = active
        self.used = used
        self.total = total
        self.expiringSoonTotal = expiringSoonTotal
        self.expiringSoonCount = expiringSoonCount
        self.lastUpdatedAt = lastUpdatedAt
        self.now = now
        self.unreadable = unreadable
        self.hasBarcode = hasBarcode
    }

    public static func make(
        vouchers: [Voucher],
        unreadable: Int,
        now: Int64 = Voucher.currentTimeMillis()
    ) -> HomeUiState {
        let sections = VoucherSections.of(vouchers)
        let valid = vouchers.filter { $0.countsToTotal(now: now) }
        let expiringSoon = valid.filter { $0.isExpiringSoon(now: now) }
        return HomeUiState(
            loading: false,
            active: sections.active,
            used: sections.used,
            total: valid.reduce(0) { $0 + ($1.balance ?? 0) },
            expiringSoonTotal: expiringSoon.reduce(0) { $0 + ($1.balance ?? 0) },
            expiringSoonCount: expiringSoon.count,
            lastUpdatedAt: vouchers.compactMap(\.lastUpdatedAt).max(),
            now: now,
            unreadable: unreadable,
            hasBarcode: !sections.barcodeList(initialId: nil, now: now).isEmpty
        )
    }
}

@MainActor
@Observable
public final class HomeViewModel {
    public private(set) var state = HomeUiState()

    private let repository: any VoucherRepositoryProtocol
    private let registerVoucher: RegisterVoucherUseCase
    private let deleteVoucher: DeleteVoucherUseCase

    private var latestVouchers: [Voucher] = []
    private var latestUnreadable = 0
    private var hasLoadedVouchers = false
    private var observeTasks: [Task<Void, Never>] = []

    public init(
        repository: any VoucherRepositoryProtocol,
        registerVoucher: RegisterVoucherUseCase,
        deleteVoucher: DeleteVoucherUseCase
    ) {
        self.repository = repository
        self.registerVoucher = registerVoucher
        self.deleteVoucher = deleteVoucher
    }

    public func startObserving() {
        guard observeTasks.isEmpty else { return }
        let vouchersTask = Task { [weak self] in
            guard let self else { return }
            for await vouchers in self.repository.observeVouchers() {
                self.latestVouchers = vouchers
                self.hasLoadedVouchers = true
                self.rebuildState()
            }
        }
        let unreadableTask = Task { [weak self] in
            guard let self else { return }
            for await count in self.repository.observeUnreadableCount() {
                self.latestUnreadable = count
                if self.hasLoadedVouchers {
                    self.rebuildState()
                }
            }
        }
        observeTasks = [vouchersTask, unreadableTask]
    }

    public func refreshNow() {
        if hasLoadedVouchers {
            rebuildState()
        }
    }

    private func rebuildState() {
        state = HomeUiState.make(vouchers: latestVouchers, unreadable: latestUnreadable)
    }

    public func register(code: String, memo: String) async throws -> RegisterVoucherUseCase.Result {
        try await registerVoucher(rawCode: code, memo: memo)
    }

    public func updateMemo(id: String, memo: String) {
        Task { [weak self] in
            try? await self?.repository.updateMemo(id: id, memo: memo)
        }
    }

    public func delete(id: String) {
        Task { [weak self] in
            try? await self?.deleteVoucher(id: id)
        }
    }

    public func deleteUnreadable() {
        Task { [weak self] in
            try? await self?.repository.deleteUnreadable()
        }
    }
}
