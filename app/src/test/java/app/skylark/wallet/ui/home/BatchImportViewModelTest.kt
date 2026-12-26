package app.skylark.wallet.ui.home

import app.skylark.wallet.domain.usecase.RegisterVouchersUseCase
import app.skylark.wallet.testing.FakeVoucherRepository
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class BatchImportViewModelTest {

    private val repository = FakeVoucherRepository()
    private val viewModel by lazy { BatchImportViewModel(RegisterVouchersUseCase(repository)) }

    @Before
    fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())

    @After
    fun tearDown() = Dispatchers.resetMain()

    @Test
    fun `registers only selected codes with memo and reports the result`() = runTest {
        viewModel.open("AAA-111-BBB CCC-222-DDD", memo = "first")
        viewModel.select(setOf("CCC222DDD"))
        viewModel.updateMemo("edited")
        viewModel.register(startRefresh = true)

        val result = viewModel.registered.first()
        val saved = repository.getVouchers().single()
        assertEquals("CCC222DDD", saved.code9)
        assertEquals("edited", saved.memo)
        assertEquals(listOf(saved.id), result.voucherIds)
        assertTrue(result.startRefresh)
        assertNull(viewModel.preview)
    }

    @Test
    fun `does not open the sheet without candidates`() = runTest {
        repository.add("AAA111BBB", "")
        assertEquals(1, viewModel.open("AAA-111-BBB").duplicateCount)
        assertNull(viewModel.preview)
    }

    @Test
    fun `new text replaces selection and memo`() = runTest {
        viewModel.open("AAA-111-BBB")
        viewModel.updateMemo("old")
        viewModel.select(emptySet())
        viewModel.open("CCC-222-DDD")

        assertEquals(setOf("CCC222DDD"), viewModel.preview?.selected)
        assertEquals("", viewModel.preview?.memo)
    }

    @Test
    fun `failure keeps selection and memo and allows retry`() = runTest {
        viewModel.open("AAA-111-BBB CCC-222-DDD", memo = "memo")
        viewModel.select(setOf("AAA111BBB"))
        repository.addFailure = IllegalStateException("broken")
        viewModel.register(startRefresh = false)

        val failed = viewModel.preview!!
        assertTrue(failed.failed)
        assertFalse(failed.registering)
        assertEquals(setOf("AAA111BBB"), failed.selected)
        assertEquals("memo", failed.memo)

        repository.addFailure = null
        viewModel.register(startRefresh = false)
        assertEquals(1, viewModel.registered.first().voucherIds.size)
        assertNull(viewModel.preview)
    }

    @Test
    fun `sheet stays and new text waits while registering`() = runTest {
        val gate = CompletableDeferred<Unit>()
        repository.addGate = gate
        viewModel.open("AAA-111-BBB")
        viewModel.register(startRefresh = false)
        viewModel.close()
        assertNotNull(viewModel.preview)

        val next = async(UnconfinedTestDispatcher(testScheduler)) { viewModel.open("AAA-111-BBB CCC-222-DDD") }
        assertEquals(listOf("AAA111BBB"), viewModel.preview?.candidates)
        gate.complete(Unit)

        assertEquals(1, next.await().duplicateCount)
        assertEquals(listOf("CCC222DDD"), viewModel.preview?.candidates)
    }
}
