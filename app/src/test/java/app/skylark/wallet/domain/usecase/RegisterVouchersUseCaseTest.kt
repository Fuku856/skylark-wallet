package app.skylark.wallet.domain.usecase

import app.skylark.wallet.domain.model.ImportSummary
import app.skylark.wallet.domain.model.Voucher
import app.skylark.wallet.domain.model.VoucherBackup
import app.skylark.wallet.domain.model.VoucherResult
import app.skylark.wallet.domain.repository.VoucherRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

class RegisterVouchersUseCaseTest {

    private class FakeRepository : VoucherRepository {
        val vouchers = MutableStateFlow<List<Voucher>>(emptyList())

        override fun observeVouchers(): Flow<List<Voucher>> = vouchers
        override suspend fun getVouchers(): List<Voucher> = vouchers.value
        override suspend fun getVoucher(id: String): Voucher? = vouchers.value.firstOrNull { it.id == id }
        override suspend fun findByCode(code9: String): Voucher? = vouchers.value.firstOrNull { it.code9 == code9 }

        override suspend fun add(code9: String, memo: String): Voucher = addAll(listOf(code9), memo).single()

        override suspend fun addAll(codes: List<String>, memo: String): List<Voucher> {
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

    @Test
    fun `classify separates candidates and duplicates`() = runTest {
        val repository = FakeRepository()
        repository.add("AAA111BBB", "existing")
        val useCase = RegisterVouchersUseCase(repository)

        val result = useCase.classify(
            listOf("AAA-111-BBB", "CCC-222-DDD", "CCC222DDD", "invalid", "EEE333FFF"),
        )

        assertEquals(listOf("CCC222DDD", "EEE333FFF"), result.candidates)
        assertEquals(1, result.duplicateCount)
    }

    @Test
    fun `invoke registers new codes with normalized memo and skips duplicates`() = runTest {
        val repository = FakeRepository()
        repository.add("AAA111BBB", "existing")
        val useCase = RegisterVouchersUseCase(repository)

        val result = useCase(listOf("AAA111BBB", "CCC222DDD", "EEE333FFF"), "  line1\nline2  ")

        assertEquals(listOf("CCC222DDD", "EEE333FFF"), result.registered.map { it.code9 })
        assertEquals(listOf("line1 line2", "line1 line2"), result.registered.map { it.memo })
        assertEquals(1, result.skippedDuplicate)
        assertEquals(3, repository.getVouchers().size)
    }
}
