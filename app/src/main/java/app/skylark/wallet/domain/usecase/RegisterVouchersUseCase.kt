package app.skylark.wallet.domain.usecase

import app.skylark.wallet.domain.model.CodeNormalizer
import app.skylark.wallet.domain.model.MemoNormalizer
import app.skylark.wallet.domain.model.Voucher
import app.skylark.wallet.domain.repository.VoucherRepository
import javax.inject.Inject

/**
 * 複数のご優待番号を重複除外して一括登録するユースケース。
 */
class RegisterVouchersUseCase @Inject constructor(
    private val repository: VoucherRepository,
) {
    data class Classification(
        val candidates: List<String>,
        val duplicateCount: Int,
        /** 上限を超えたため [candidates] に入れなかった件数。 */
        val omittedCount: Int = 0,
    )

    data class BatchResult(
        val registered: List<Voucher>,
        val skippedDuplicate: Int,
    )

    /** 登録済みを除き、残りを先頭から [limit] 件まで候補にする。 */
    suspend fun classify(rawCodes: List<String>, limit: Int = Int.MAX_VALUE): Classification {
        val normalized = rawCodes
            .map { CodeNormalizer.normalize(it) }
            .filter { CodeNormalizer.isValid(it) }
            .distinct()
        if (normalized.isEmpty()) return Classification(emptyList(), 0)
        val existing = repository.getVouchers().mapTo(mutableSetOf()) { it.code9 }
        val candidates = ArrayList<String>(normalized.size)
        var duplicateCount = 0
        for (code in normalized) {
            if (code in existing) {
                duplicateCount++
            } else {
                candidates.add(code)
            }
        }
        return Classification(
            candidates = candidates.take(limit),
            duplicateCount = duplicateCount,
            omittedCount = (candidates.size - limit).coerceAtLeast(0),
        )
    }

    suspend operator fun invoke(codes: List<String>, memo: String): BatchResult {
        val classified = classify(codes)
        val registered = if (classified.candidates.isNotEmpty()) {
            repository.addAll(classified.candidates, MemoNormalizer.normalize(memo))
        } else {
            emptyList()
        }
        return BatchResult(registered = registered, skippedDuplicate = classified.duplicateCount)
    }
}
