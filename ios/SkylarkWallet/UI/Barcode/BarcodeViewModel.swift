import Foundation
import Observation

/// バーコード表示画面の状態管理（Android 版 BarcodeViewModel.kt / OpenedOrder.kt 準拠）。
@MainActor
@Observable
public final class BarcodeViewModel {
    public private(set) var loading = true
    public private(set) var vouchers: [Voucher] = []
    public let initialVoucherId: String?
    public let autoBrightness: Bool

    private var openedOrderIds: [String]?
    private let repository: any VoucherRepositoryProtocol
    private let barcodeOrder: BarcodeOrder
    private var observeTask: Task<Void, Never>?

    public init(
        initialVoucherId: String?,
        repository: any VoucherRepositoryProtocol,
        barcodeOrder: BarcodeOrder,
        autoBrightness: Bool
    ) {
        self.initialVoucherId = initialVoucherId
        self.repository = repository
        self.barcodeOrder = barcodeOrder
        self.autoBrightness = autoBrightness
    }

    public func startObserving() {
        guard observeTask == nil else { return }
        observeTask = Task { [weak self] in
            guard let self else { return }
            for await all in self.repository.observeVouchers() {
                self.apply(all: all, now: Voucher.currentTimeMillis())
            }
        }
    }

    public func stopObserving() {
        observeTask?.cancel()
        observeTask = nil
    }

    /// 表示中に残高・期限が更新されても、開いた時点の券の並びを保つ。
    public func apply(all: [Voucher], now: Int64) {
        let sorted = VoucherSections.of(all).barcodeList(
            initialId: initialVoucherId,
            now: now,
            order: barcodeOrder
        )
        let ordered: [Voucher]
        if let openedOrderIds {
            ordered = VoucherSections.keepOrder(sorted, ids: openedOrderIds)
        } else {
            ordered = sorted
        }
        openedOrderIds = ordered.map(\.id)
        vouchers = ordered
        loading = false
    }
}
