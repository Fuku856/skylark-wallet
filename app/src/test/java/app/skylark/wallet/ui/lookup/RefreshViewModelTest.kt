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
import okhttp3.OkHttpClient
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RefreshViewModelTest {

    private val repository = FakeVoucherRepository()
    private var currentViewModel: RefreshViewModel? = null

    private fun TestScope.createViewModel(): RefreshViewModel {
        val dispatcher = StandardTestDispatcher(testScheduler)
        Dispatchers.setMain(dispatcher)
        return RefreshViewModel(
            voucherRepository = repository,
            saveLookupResult = SaveLookupResultUseCase(
                voucherRepository = repository,
                inliner = BarcodeImageInliner(OkHttpClient()),
                parseDispatcher = dispatcher,
            ),
            isTermsAgreed = { true },
        ).also { currentViewModel = it }
    }

    @After
    fun tearDown() {
        currentViewModel?.cancel()
        currentViewModel = null
        Dispatchers.resetMain()
    }

    @Test
    fun `rate limited error finishes with long duration and without retry option`() = runTest {
        val viewModel = createViewModel()
        val id = repository.add("AAA111BBB", "first").id

        viewModel.refreshOne(id)
        runCurrent()
        assertTrue(viewModel.state.value is RefreshViewModel.UiState.Active)

        viewModel.onPageProblem(RefreshViewModel.PageProblem.RateLimited)
        val event = viewModel.events.first() as RefreshViewModel.Event.Failed
        assertEquals(R.string.error_rate_limited, event.message)
        assertFalse(event.canRetry)
        assertTrue(event.longDuration)
        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)

        viewModel.retry()
        runCurrent()
        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)
    }

    @Test
    fun `network error allows retry from interrupted voucher`() = runTest {
        val viewModel = createViewModel()
        val id = repository.add("AAA111BBB", "first").id

        viewModel.refreshOne(id)
        runCurrent()

        viewModel.onPageProblem(RefreshViewModel.PageProblem.Network)
        val event = viewModel.events.first() as RefreshViewModel.Event.Failed
        assertEquals(R.string.error_network, event.message)
        assertTrue(event.canRetry)
        assertTrue(event.longDuration)
        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)

        viewModel.retry()
        runCurrent()
        val resumed = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(id, resumed.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, resumed.phase)
    }

    @Test
    fun `single refresh finishes immediately without waiting`() = runTest {
        val viewModel = createViewModel()
        val id = repository.add("AAA111BBB", "first").id

        viewModel.refreshOne(id)
        runCurrent()

        submitHtml(viewModel, SUCCESS_HTML)
        runCurrent()

        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)
        val event = viewModel.events.first() as RefreshViewModel.Event.Updated
        assertEquals(id, event.voucher.id)
        assertEquals(500, event.balance)
    }

    @Test
    fun `batch refresh waits before loading next voucher and ignores skip during wait`() = runTest {
        val viewModel = createViewModel()
        val firstId = repository.add("AAA111BBB", "first").id
        val secondId = repository.add("CCC222DDD", "second").id

        viewModel.refreshVouchers(listOf(firstId, secondId))
        runCurrent()
        assertEquals(firstId, (viewModel.state.value as RefreshViewModel.UiState.Active).target.id)

        submitHtml(viewModel, SUCCESS_HTML)
        runCurrent()
        val waiting = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(RefreshViewModel.Phase.WaitingNext, waiting.phase)
        assertEquals(firstId, waiting.target.id)

        viewModel.skip()
        runCurrent()
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(RefreshViewModel.BATCH_INTERVAL_MILLIS - 1)
        runCurrent()
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(1)
        runCurrent()
        val second = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(secondId, second.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, second.phase)

        submitHtml(viewModel, SUCCESS_HTML)
        runCurrent()
        assertEquals(RefreshViewModel.UiState.Idle, viewModel.state.value)
        assertEquals(
            RefreshViewModel.Event.BatchFinished(succeeded = 2, total = 2),
            viewModel.events.first(),
        )
    }

    @Test
    fun `skip during loading advances immediately and rate limit reports batch progress`() = runTest {
        val viewModel = createViewModel()
        val firstId = repository.add("AAA111BBB", "first").id
        val secondId = repository.add("CCC222DDD", "second").id
        val thirdId = repository.add("EEE333FFF", "third").id

        viewModel.refreshVouchers(listOf(firstId, secondId, thirdId))
        runCurrent()

        submitHtml(viewModel, SUCCESS_HTML)
        runCurrent()
        advanceTimeBy(RefreshViewModel.BATCH_INTERVAL_MILLIS)
        runCurrent()
        assertEquals(secondId, (viewModel.state.value as RefreshViewModel.UiState.Active).target.id)

        viewModel.skip()
        runCurrent()
        val third = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(thirdId, third.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, third.phase)

        viewModel.onPageProblem(RefreshViewModel.PageProblem.RateLimited)
        val event = viewModel.events.first() as RefreshViewModel.Event.Failed
        assertEquals(R.string.error_rate_limited, event.message)
        assertFalse(event.canRetry)
        assertTrue(event.longDuration)
        assertEquals(RefreshViewModel.Event.BatchFinished(succeeded = 1, total = 3), event.batchProgress)
    }

    @Test
    fun `invalid code during batch waits before loading next voucher`() = runTest {
        val viewModel = createViewModel()
        val firstId = repository.add("AAA111BBB", "first").id
        val secondId = repository.add("CCC222DDD", "second").id

        viewModel.refreshVouchers(listOf(firstId, secondId))
        runCurrent()

        submitHtml(viewModel, INVALID_CODE_HTML)
        runCurrent()
        val event = viewModel.events.first() as RefreshViewModel.Event.Failed
        assertEquals(R.string.error_invalid_code, event.message)
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(RefreshViewModel.BATCH_INTERVAL_MILLIS - 1)
        runCurrent()
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(1)
        runCurrent()
        val next = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(secondId, next.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, next.phase)
    }

    @Test
    fun `captcha mismatch retries after waiting interval`() = runTest {
        val viewModel = createViewModel()
        val id = repository.add("AAA111BBB", "first").id

        viewModel.refreshOne(id)
        runCurrent()

        submitHtml(viewModel, CAPTCHA_MISMATCH_HTML)
        runCurrent()
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(RefreshViewModel.BATCH_INTERVAL_MILLIS - 1)
        runCurrent()
        assertEquals(RefreshViewModel.Phase.WaitingNext, (viewModel.state.value as RefreshViewModel.UiState.Active).phase)

        advanceTimeBy(1)
        runCurrent()
        val retried = viewModel.state.value as RefreshViewModel.UiState.Active
        assertEquals(id, retried.target.id)
        assertEquals(RefreshViewModel.Phase.LoadingPage, retried.phase)
        assertTrue(retried.retrying)
        assertEquals("認証に失敗しました", retried.retryMessage)
    }

    private fun submitHtml(viewModel: RefreshViewModel, html: String) {
        viewModel.onInputReady()
        viewModel.onSubmitting()
        // BarcodeImageInliner（Dispatchers.IO）を呼ばずに状態遷移を決定論的に検証する
        viewModel.onResultPage(html, url = "", cookie = null)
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

        val INVALID_CODE_HTML = """
            <!DOCTYPE html>
            <html>
            <body>
              <form name="codeform">
                <p class="err">ご優待番号が無効です</p>
              </form>
            </body>
            </html>
        """.trimIndent()

        val CAPTCHA_MISMATCH_HTML = """
            <!DOCTYPE html>
            <html>
            <body>
              <form name="codeform">
                <p class="err">認証に失敗しました</p>
              </form>
            </body>
            </html>
        """.trimIndent()
    }
}
