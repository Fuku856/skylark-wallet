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
    )

    data class BatchResult(
        val registered: List<Voucher>,
        val skippedDuplicate: Int,
    )

    suspend fun classify(rawCodes: List<String>): Classification {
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
        return Classification(candidates, duplicateCount)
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
