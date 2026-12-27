package app.skylark.wallet.ui.lookup

import android.net.http.SslError
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import app.skylark.wallet.data.remote.ResultParser
import app.skylark.wallet.diagnostics.DebugLog
import app.skylark.wallet.ui.common.applyLookupSettings
import org.jsoup.Jsoup
import java.io.ByteArrayInputStream

/** WebView で起きたことを照会の状態（[RefreshViewModel]）へ伝える。 */
interface LookupPageListener {
    fun onInputReady()
    fun onSubmitting()
    fun onResultPage(html: String, url: String, cookie: String?)
    fun onPageProblem(problem: RefreshViewModel.PageProblem)
}

/**
 * サイトの入力画面を開き、[loadKey] が変わるたびに開き直す。照会が終わって画面から外れたら、
 * Cookie と DOM ストレージをすべて消す（一括更新の途中では消さない）。
 */
@Composable
fun LookupWebView(
    code9: String,
    agree: Boolean,
    loadKey: Int,
    listener: LookupPageListener,
    modifier: Modifier = Modifier,
) {
    val currentListener by rememberUpdatedState(listener)
    var driver by remember { mutableStateOf<LookupPageDriver?>(null) }

    AndroidView(
        modifier = modifier,
        factory = { context ->
            WebView(context).apply {
                layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                applyLookupSettings()
                // reCAPTCHA は google.com の iframe で動くため、この WebView だけサードパーティ Cookie を受け付ける
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                val pageDriver = LookupPageDriver(
                    this,
                    object : LookupPageListener {
                        override fun onInputReady() = currentListener.onInputReady()
                        override fun onSubmitting() = currentListener.onSubmitting()
                        override fun onResultPage(html: String, url: String, cookie: String?) =
                            currentListener.onResultPage(html, url, cookie)
                        override fun onPageProblem(problem: RefreshViewModel.PageProblem) =
                            currentListener.onPageProblem(problem)
                    },
                )
                webViewClient = pageDriver.client
                driver = pageDriver
            }
        },
        onRelease = { webView ->
            driver?.release()
            webView.stopLoading()
            webView.clearHistory()
            webView.destroy()
            // 公開静的ファイル（CSS / JS / ロゴ）のキャッシュを残してサイトへのリクエスト数を抑える。
            // 結果ページのサブリソース（バーコード画像等）は shouldInterceptRequest で読み込まない。
            CookieManager.getInstance().removeAllCookies(null)
            CookieManager.getInstance().flush()
            WebStorage.getInstance().deleteAllData()
        },
    )

    LaunchedEffect(driver, loadKey) {
        driver?.load(code9, agree)
    }
}

/**
 * 入力画面での自動操作。サイトのページ（[LookupHost.isAllowed]）でだけ JavaScript を実行する。
 *
 * 1. 入力画面を読み込んだら、メンテナンスでないか・入力フォームがあるかを確かめ、番号と規約の同意を入れる
 * 2. reCAPTCHA のトークンが入るまで [POLL_MILLIS] ごとに確かめる（チェックは人が行う）
 * 3. トークンが入ったら送信ボタンを押し、次に読み込んだページを結果として渡す
 *
 * JS ブリッジ（addJavascriptInterface）は reCAPTCHA の iframe にも公開されてしまうため使わず、
 * evaluateJavascript の戻り値だけでやり取りする。
 */
class LookupPageDriver(
    private val webView: WebView,
    private val listener: LookupPageListener,
) {
    private val handler = Handler(Looper.getMainLooper())

    /** 読み込みのたびに増やし、古い読み込みのコールバックを捨てる。 */
    private var generation = 0
    private var code9: String? = null
    private var agree = false
    private var inputHandled = false
    @Volatile
    private var submitted = false
    private var resultHandled = false
    private var failed = false

    private val poll = Runnable { checkToken(generation) }

    /** 画面の回転などで WebView の幅が変わったら、チェックボックスの拡大率を入れ直す。 */
    private val layoutListener = View.OnLayoutChangeListener { _, left, _, right, _, oldLeft, _, oldRight, _ ->
        if (right - left != oldRight - oldLeft) updateAnchorScale()
    }

    init {
        webView.addOnLayoutChangeListener(layoutListener)
    }

    /** 入力画面や結果ページが [PAGE_TIMEOUT_MILLIS] たっても出なければ想定外として終える。 */
    private val pageTimeout = Runnable {
        DebugLog.log("lookup", "page timeout submitted=$submitted")
        fail(RefreshViewModel.PageProblem.Unexpected)
    }

    val client = object : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            // reCAPTCHA の iframe などサブフレームの遷移は止めない。画面全体はサイト以外へ遷移させない
            if (!request.isForMainFrame) return false
            val allowed = LookupHost.isAllowed(request.url.toString())
            if (!allowed) DebugLog.log("lookup", "blocked navigation host=${request.url.host}")
            return !allowed
        }

        override fun onPageFinished(view: WebView, url: String?) {
            handlePageFinished(url)
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (!request.isForMainFrame) return
            DebugLog.log("lookup", "load error code=${error.errorCode}")
            fail(RefreshViewModel.PageProblem.Network)
        }

        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
            val url = request.url.toString()
            if (shouldSkipSubresource(submitted, request.isForMainFrame, url)) {
                DebugLog.log("lookup", "skip subresource path=${pathOf(url)}")
                return WebResourceResponse(
                    "text/plain",
                    "utf-8",
                    204,
                    "No Content",
                    mapOf("Cache-Control" to "no-store"),
                    ByteArrayInputStream(ByteArray(0)),
                )
            }
            return super.shouldInterceptRequest(view, request)
        }

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: WebResourceResponse) {
            if (!request.isForMainFrame) return
            DebugLog.log("lookup", "http error status=${errorResponse.statusCode}")
            httpErrorProblem(errorResponse.statusCode)?.let(::fail)
        }

        override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
            handler.cancel()
            DebugLog.log("lookup", "ssl error primary=${error.primaryError}")
            fail(RefreshViewModel.PageProblem.Network)
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            // WebView はもう使えないので照会を終える（画面から外れたときに破棄される）
            DebugLog.log("lookup", "render process gone crash=${detail.didCrash()}")
            fail(RefreshViewModel.PageProblem.Unexpected)
            return true
        }
    }

    /** 新しく入力画面を開く。 */
    fun load(code9: String, agree: Boolean) {
        generation++
        handler.removeCallbacks(poll)
        this.code9 = code9
        this.agree = agree
        inputHandled = false
        submitted = false
        resultHandled = false
        failed = false
        handler.removeCallbacks(pageTimeout)
        handler.postDelayed(pageTimeout, PAGE_TIMEOUT_MILLIS)
        webView.stopLoading()
        webView.loadUrl(LookupHost.INPUT_URL)
    }

    fun release() {
        generation++
        handler.removeCallbacksAndMessages(null)
        webView.removeOnLayoutChangeListener(layoutListener)
    }

    private fun fail(problem: RefreshViewModel.PageProblem) {
        if (failed) return
        failed = true
        generation++
        handler.removeCallbacks(poll)
        handler.removeCallbacks(pageTimeout)
        listener.onPageProblem(problem)
    }

    private fun handlePageFinished(url: String?) {
        DebugLog.log(
            "lookup",
            "page finished allowed=${LookupHost.isAllowed(url)} path=${url?.let { pathOf(it) }} " +
                "progress=${webView.progress} submitted=$submitted",
        )
        if (failed || url == null || !LookupHost.isAllowed(url)) return
        if (submitted) {
            if (resultHandled) return
            resultHandled = true
        } else {
            if (inputHandled) return
            inputHandled = true
        }
        val gen = generation
        webView.evaluateJavascript(LookupScript.OUTER_HTML) { raw ->
            if (gen != generation) return@evaluateJavascript
            val html = LookupScript.decodeString(raw) ?: run {
                DebugLog.log("lookup", "outer html unavailable raw=${raw?.take(40)}")
                return@evaluateJavascript fail(RefreshViewModel.PageProblem.Unexpected)
            }
            if (submitted) {
                // 読み込み途中の空の文書なら、次の onPageFinished を待つ
                if (isBlankDocument(html)) {
                    DebugLog.log("lookup", "blank result page length=${html.length}")
                    resultHandled = false
                    return@evaluateJavascript
                }
                handler.removeCallbacks(poll)
                handler.removeCallbacks(pageTimeout)
                listener.onResultPage(html, url, CookieManager.getInstance().getCookie(url))
            } else {
                handleInputPage(html, gen)
            }
        }
    }

    private fun handleInputPage(html: String, gen: Int) {
        val doc = Jsoup.parse(html)
        if (ResultParser.isMaintenance(doc)) return fail(RefreshViewModel.PageProblem.Maintenance)
        if (!ResultParser.isInputForm(doc)) {
            DebugLog.log("lookup", "not input page length=${html.length} title=${doc.title()} body=${doc.body()?.childrenSize()}")
            // WebView は読み込みの途中（空の文書）でも onPageFinished を呼ぶことがあるので、中身の無いページなら
            // 次の onPageFinished を待つ。中身のある別のページなら想定外として終える
            if (isBlankDocument(html)) {
                inputHandled = false
                return
            }
            return fail(RefreshViewModel.PageProblem.Unexpected)
        }
        handler.removeCallbacks(pageTimeout)
        val code = code9 ?: return
        val script = runCatching { LookupScript.fill(code, agree, viewWidthDp()) }.getOrNull()
            ?: return fail(RefreshViewModel.PageProblem.Unexpected)
        webView.evaluateJavascript(script) { raw ->
            if (gen != generation) return@evaluateJavascript
            val result = LookupScript.decodeString(raw)
            if (result != LookupScript.RESULT_OK) {
                DebugLog.log("lookup", "fill result=$result")
                return@evaluateJavascript fail(RefreshViewModel.PageProblem.Unexpected)
            }
            listener.onInputReady()
            handler.postDelayed(poll, POLL_MILLIS)
        }
    }

    private fun checkToken(gen: Int) {
        if (gen != generation || submitted) return
        webView.evaluateJavascript(LookupScript.TOKEN_READY) { raw ->
            if (gen != generation || submitted) return@evaluateJavascript
            if (raw == "true") submit(gen) else handler.postDelayed(poll, POLL_MILLIS)
        }
    }

    private fun submit(gen: Int) {
        submitted = true
        handler.removeCallbacks(pageTimeout)
        handler.postDelayed(pageTimeout, PAGE_TIMEOUT_MILLIS)
        listener.onSubmitting()
        webView.evaluateJavascript(LookupScript.SUBMIT) { raw ->
            if (gen != generation) return@evaluateJavascript
            when (val result = LookupScript.decodeString(raw)) {
                LookupScript.RESULT_OK -> Unit
                LookupScript.RESULT_NO_TOKEN -> {
                    // 送る直前にトークンの期限が切れた。もう一度チェックしてもらう
                    submitted = false
                    handler.removeCallbacks(pageTimeout)
                    listener.onInputReady()
                    handler.postDelayed(poll, POLL_MILLIS)
                }
                else -> {
                    DebugLog.log("lookup", "submit result=$result")
                    fail(RefreshViewModel.PageProblem.Unexpected)
                }
            }
        }
    }

    private fun updateAnchorScale() {
        if (!inputHandled || submitted || failed || !LookupHost.isAllowed(webView.url)) return
        webView.evaluateJavascript(LookupScript.updateAnchorScale(viewWidthDp()), null)
    }

    /** WebView の幅（dp）。まだ配置されていなければ画面の幅を使う。 */
    private fun viewWidthDp(): Float {
        val metrics = webView.resources.displayMetrics
        val px = webView.width.takeIf { it > 0 } ?: metrics.widthPixels
        return px / metrics.density
    }

    private fun isBlankDocument(html: String): Boolean = (Jsoup.parse(html).body()?.childrenSize() ?: 0) == 0

    private fun pathOf(url: String): String = runCatching { java.net.URI(url).path }.getOrNull() ?: "?"

    companion object {
        private const val POLL_MILLIS = 500L
        private const val PAGE_TIMEOUT_MILLIS = 30_000L
        private const val HTTP_FORBIDDEN = 403
        private const val HTTP_TOO_MANY_REQUESTS = 429
        private const val HTTP_SERVICE_UNAVAILABLE = 503

        internal fun httpErrorProblem(statusCode: Int): RefreshViewModel.PageProblem? = when (statusCode) {
            HTTP_FORBIDDEN, HTTP_TOO_MANY_REQUESTS -> RefreshViewModel.PageProblem.RateLimited
            HTTP_SERVICE_UNAVAILABLE -> RefreshViewModel.PageProblem.Maintenance
            else -> null
        }

        internal fun shouldSkipSubresource(
            submitted: Boolean,
            isForMainFrame: Boolean,
            url: String?,
        ): Boolean = submitted && !isForMainFrame && LookupHost.isAllowed(url)
    }
}
