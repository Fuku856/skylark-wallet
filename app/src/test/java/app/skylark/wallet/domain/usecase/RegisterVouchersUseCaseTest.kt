package app.skylark.wallet.domain.usecase

import app.skylark.wallet.testing.FakeVoucherRepository
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

class RegisterVouchersUseCaseTest {

    @Test
    fun `classify separates candidates and duplicates`() = runTest {
        val repository = FakeVoucherRepository()
        repository.add("AAA111BBB", "existing")
        val useCase = RegisterVouchersUseCase(repository)

        val result = useCase.classify(
            listOf("AAA-111-BBB", "CCC-222-DDD", "CCC222DDD", "invalid", "EEE333FFF"),
        )

        assertEquals(listOf("CCC222DDD", "EEE333FFF"), result.candidates)
        assertEquals(1, result.duplicateCount)
    }

    @Test
    fun `classify applies limit after removing duplicates and reports the rest`() = runTest {
        val repository = FakeVoucherRepository()
        repository.add("AAA111BBB", "existing")
        val useCase = RegisterVouchersUseCase(repository)

        val result = useCase.classify(listOf("AAA111BBB", "CCC222DDD", "EEE333FFF", "GGG444HHH"), limit = 2)

        assertEquals(listOf("CCC222DDD", "EEE333FFF"), result.candidates)
        assertEquals(1, result.duplicateCount)
        assertEquals(1, result.omittedCount)
    }

    @Test
    fun `invoke registers new codes with normalized memo and skips duplicates`() = runTest {
        val repository = FakeVoucherRepository()
        repository.add("AAA111BBB", "existing")
        val useCase = RegisterVouchersUseCase(repository)

        val result = useCase(listOf("AAA111BBB", "CCC222DDD", "EEE333FFF"), "  line1\nline2  ")

        assertEquals(listOf("CCC222DDD", "EEE333FFF"), result.registered.map { it.code9 })
        assertEquals(listOf("line1 line2", "line1 line2"), result.registered.map { it.memo })
        assertEquals(1, result.skippedDuplicate)
        assertEquals(3, repository.getVouchers().size)
    }
}
