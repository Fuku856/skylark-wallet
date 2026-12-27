package app.skylark.wallet.ui.lookup

import app.skylark.wallet.R
import app.skylark.wallet.data.remote.BarcodeImageInliner
import app.skylark.wallet.domain.usecase.SaveLookupResultUseCase
import app.skylark.wallet.testing.FakeVoucherRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.yield
import okhttp3.OkHttpClient
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RefreshViewModelTest {

    private val repository = FakeVoucherRepository()

    private fun TestScope.createViewModel(): RefreshViewModel {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        return RefreshViewModel(
            voucherRepository = repository,
            saveLookupResult = SaveLookupResultUseCase(repository, BarcodeImageInliner(OkHttpClient())),
            isTermsAgreed = { true },
        )
    }

    @After
    fun tearDown() = Dispatchers.resetMain()

    @Test
    fun `rate limited error finishes without retry option`() = runTest {
        val viewModel = createViewModel()
        val id = repository.add("AAA111BBB", "first").id

        viewModel.refreshOne(id)
        runCurrent()
        assertTrue(viewModel.state.value is RefreshViewModel.UiState.Active)

        viewModel.onPageProblem(RefreshViewModel.PageProblem.RateLimited)
        val event = viewModel.events.first() as RefreshViewModel.Event.Failed
        assertEquals(R.string.error_rate_limited, event.message)
        assertFalse(event.canRetry)
        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)

        viewModel.retry()
        runCurrent()
        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)
    }

    @Test
    fun `batch refresh waits before loading next voucher`() = runTest {
        val viewModel = createViewModel()
        val firstId = repository.add("AAA111BBB", "first").id
        val secondId = repository.add("CCC222DDD", "second").id

        viewModel.refreshVouchers(listOf(firstId, secondId))
        runCurrent()
        assertEquals(firstId, (viewModel.state.value as RefreshViewModel.UiState.Active).target.id)

        submitSuccess(viewModel)
        val waiting = awaitPhase(viewModel, RefreshViewModel.Phase.WaitingNext)
        assertEquals(firstId, waiting.target.id)

        advanceTimeBy(RefreshViewModel.BATCH_INTERVAL_MILLIS - 1)
        runCurrent()
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(1)
        runCurrent()
        val next = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(secondId, next.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, next.phase)
        viewModel.cancel()
    }

    @Test
    fun `skip during wait advances once and rate limit reports batch progress`() = runTest {
        val viewModel = createViewModel()
        val firstId = repository.add("AAA111BBB", "first").id
        val secondId = repository.add("CCC222DDD", "second").id
        val thirdId = repository.add("EEE333FFF", "third").id

        viewModel.refreshVouchers(listOf(firstId, secondId, thirdId))
        runCurrent()

        submitSuccess(viewModel)
        awaitPhase(viewModel, RefreshViewModel.Phase.WaitingNext)

        viewModel.skip()
        runCurrent()
        val second = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(secondId, second.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, second.phase)

        viewModel.onPageProblem(RefreshViewModel.PageProblem.RateLimited)
        val event = viewModel.events.first() as RefreshViewModel.Event.Failed
        assertEquals(R.string.error_rate_limited, event.message)
        assertFalse(event.canRetry)
        assertEquals(RefreshViewModel.Event.BatchFinished(succeeded = 1, total = 3), event.batchProgress)
    }

    private suspend fun TestScope.awaitPhase(
        viewModel: RefreshViewModel,
        expected: RefreshViewModel.Phase,
    ): RefreshViewModel.UiState.Active {
        val deadline = System.currentTimeMillis() + 5_000L
        while (System.currentTimeMillis() < deadline) {
            runCurrent()
            val active = viewModel.state.value as? RefreshViewModel.UiState.Active
            if (active?.phase == expected) return active
            Thread.sleep(5)
            yield()
        }
        error("Timed out waiting for phase $expected, actual=${viewModel.state.value}")
    }

    private fun submitSuccess(viewModel: RefreshViewModel) {
        viewModel.onInputReady()
        viewModel.onSubmitting()
        viewModel.onResultPage(SUCCESS_HTML, LookupHost.INPUT_URL, cookie = null)
    }

    private companion object {
        val SUCCESS_HTML = """
            <!DOCTYPE html>
            <html>
            <body>
              <hgroup class="ticket">
                <p class="val">500<span>円</span></p>
                <p class="date">2026年 10月 19日 午後2:29時点の残高</p>
              </hgroup>
              <div class="bcode">
                <span>6674577439187</span>
              </div>
              <p class="limit">有効期限 2027 年 03月 10日 23時59分迄</p>
            </body>
            </html>
        """.trimIndent()
    }
}
