package app.skylark.wallet.testing

import app.skylark.wallet.domain.model.ImportSummary
import app.skylark.wallet.domain.model.Voucher
import app.skylark.wallet.domain.model.VoucherBackup
import app.skylark.wallet.domain.model.VoucherResult
import app.skylark.wallet.domain.repository.VoucherRepository
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow

/** メモリ上だけで動く [VoucherRepository]。 */
class FakeVoucherRepository : VoucherRepository {
    val vouchers = MutableStateFlow<List<Voucher>>(emptyList())

    /** 設定すると [addAll] がこの例外で失敗する。 */
    var addFailure: Exception? = null

    /** 設定すると [addAll] が完了を待つ。 */
    var addGate: CompletableDeferred<Unit>? = null

    override fun observeVouchers(): Flow<List<Voucher>> = vouchers
    override suspend fun getVouchers(): List<Voucher> = vouchers.value
    override suspend fun getVoucher(id: String): Voucher? = vouchers.value.firstOrNull { it.id == id }
    override suspend fun findByCode(code9: String): Voucher? = vouchers.value.firstOrNull { it.code9 == code9 }

    override suspend fun add(code9: String, memo: String): Voucher = addAll(listOf(code9), memo).single()

    override suspend fun addAll(codes: List<String>, memo: String): List<Voucher> {
        addGate?.await()
        addFailure?.let { throw it }
        val added = codes.mapIndexed { index, code ->
            Voucher(
                id = "id-${vouchers.value.size + index + 1}",
                code9 = code,
                barcode13 = null,
                balance = null,
                expiryAt = null,
                balanceCheckedAt = null,
                lastUpdatedAt = null,
                memo = memo,
                createdAt = (vouchers.value.size + index + 1).toLong(),
                hasResultHtml = false,
                lastError = null,
            )
        }
        vouchers.value += added
        return added
    }

    override suspend fun saveResult(id: String, result: VoucherResult, html: String) = Unit
    override suspend fun markError(id: String, message: String) = Unit
    override suspend fun updateMemo(id: String, memo: String) = Unit
    override suspend fun getResultHtml(id: String): String? = null
    override suspend fun delete(id: String) = Unit
    override fun observeUnreadableCount(): Flow<Int> = MutableStateFlow(0)
    override suspend fun deleteUnreadable() = Unit
    override suspend fun exportBackup(): List<VoucherBackup> = emptyList()
    override suspend fun importBackup(entries: List<VoucherBackup>): ImportSummary =
        ImportSummary(0, 0, 0)
}
