package app.skylark.wallet.ui.lookup

import app.skylark.wallet.domain.model.CodeNormalizer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

/**
 * 照会の WebView に注入する JavaScript。サイトの入力画面（`form[name=codeform]`）に合わせている。
 *
 * reCAPTCHA のチェックは人が行い、ここでは触らない。トークンの有無だけを確かめ、トークン本体はネイティブへ返さない。
 * 戻り値は `evaluateJavascript` で JSON として受け取る。
 */
object LookupScript {

    const val RESULT_OK = "ok"
    const val RESULT_NO_FORM = "no_form"
    const val RESULT_NO_WIDGET = "no_widget"
    const val RESULT_NO_TOKEN = "no_token"

    /**
     * ご優待番号を3つの欄に入れ、[agree] なら規約に同意し、reCAPTCHA の枠を画面の中央に出す。
     * 9桁として正しくない番号は例外にする。
     *
     * ページは 1024 幅を画面の幅（[viewWidthDp]）に縮小して表示するので、reCAPTCHA のチェックボックスを
     * [anchorScale] 倍に拡大し、画像チャレンジは見えている範囲の中央に収まる大きさで固定する（[FIT_CHALLENGE]）。
     */
    fun fill(code9: String, agree: Boolean, viewWidthDp: Float): String {
        val parts = CodeNormalizer.split(code9).joinToString(",") { quote(it) }
        val css = quote(anchorCss(anchorScale(viewWidthDp)))
        return """
            (function() {
              var f = document.forms['codeform'];
              if (!f) return '$RESULT_NO_FORM';
              var parts = [$parts];
              for (var i = 0; i < parts.length; i++) {
                var el = f.elements['code[' + i + ']'];
                if (!el) return '$RESULT_NO_FORM';
                el.value = parts[i];
                el.dispatchEvent(new Event('input', { bubbles: true }));
                el.dispatchEvent(new Event('change', { bubbles: true }));
              }
              var agree = f.elements['agree'];
              if (agree && $agree) {
                agree.checked = true;
                agree.dispatchEvent(new Event('change', { bubbles: true }));
              }
              var w = document.getElementById('charge-recaptcha') || f.querySelector('.g-recaptcha');
              if (!w) return '$RESULT_NO_WIDGET';
              if (!document.getElementById('$STYLE_ID')) {
                var css = document.createElement('style');
                css.id = '$STYLE_ID';
                css.textContent = $css;
                (document.head || document.documentElement).appendChild(css);
              }
              $FIT_CHALLENGE
              w.scrollIntoView({ block: 'center', inline: 'nearest' });
              return '$RESULT_OK';
            })();
        """.trimIndent()
    }

    /**
     * チェックボックス（幅 [ANCHOR_WIDTH_PX] の iframe）の拡大率。1024 幅のページを [viewWidthDp] に縮めたとき、
     * 画面上でおよそ [ANCHOR_TARGET_DP] の幅になるようにする。等倍未満にはせず、ページ幅の 9 割を超えない。
     */
    fun anchorScale(viewWidthDp: Float): Float {
        val pageScale = viewWidthDp / PAGE_WIDTH_PX
        val max = PAGE_WIDTH_PX * 0.9f / ANCHOR_WIDTH_PX
        if (pageScale <= 0f || pageScale.isNaN()) return max
        return (ANCHOR_TARGET_DP / (ANCHOR_WIDTH_PX * pageScale)).coerceIn(1f, max)
    }

    /**
     * チェックボックスを拡大する CSS。reCAPTCHA は非同期に描画されるので、要素へ直接ではなくスタイルシートで当てる。
     * transform は場所を取らないので、枠の高さを拡大後に合わせて下の内容と重ならないようにする。
     */
    private fun anchorCss(scale: Float): String {
        val s = String.format(Locale.ROOT, "%.3f", scale)
        val height = String.format(Locale.ROOT, "%.1f", ANCHOR_HEIGHT_PX * scale)
        return "#charge-recaptcha{display:block!important;height:${height}px!important;}" +
            "#charge-recaptcha>div{transform:scale($s)!important;transform-origin:50% 0!important;" +
            "margin-left:auto!important;margin-right:auto!important;}"
    }

    /**
     * 画像チャレンジ（bframe の iframe）を、見えている範囲（visualViewport）の中央へ、収まる大きさで固定する。
     * reCAPTCHA はチャレンジをチェックボックスの位置を基準にページ内へ置くため、そのままだと画面の外へはみ出すことがある。
     *
     * 動かすのは iframe の親（吹き出し本体）だけで、表示・非表示を切り替える外側の要素と、外側をタップすると閉じる
     * 全面の膜には触らない。ページが変わるか、reCAPTCHA が位置を変えるか、ピンチズーム・スクロールのたびに置き直す。
     * 書き込んだ値は data 属性に覚え、同じなら書かない（自分の書き込みで MutationObserver が回り続けないように）。
     */
    private val FIT_CHALLENGE = """
        if (!window.__skylarkFitChallenge) {
          window.__skylarkFitChallenge = true;
          var queued = false;
          var fit = function() {
            queued = false;
            var frame = document.querySelector('iframe[src*="/recaptcha/"][src*="/bframe"]');
            var box = frame && frame.parentElement;
            if (!box) return;
            var iw = frame.offsetWidth, ih = frame.offsetHeight;
            if (!iw || !ih) return;
            var vv = window.visualViewport;
            var vw = vv ? vv.width : window.innerWidth;
            var vh = vv ? vv.height : window.innerHeight;
            var x = Math.round((vv ? vv.offsetLeft : 0) + vw / 2);
            var y = Math.round((vv ? vv.offsetTop : 0) + vh / 2);
            var s = (Math.min(vw * $CHALLENGE_FILL / iw, vh * $CHALLENGE_FILL / ih)).toFixed(3);
            var key = [iw, ih, x, y, s].join(',');
            if (box.getAttribute('data-skylark-fit') === key && box.style.position === 'fixed') return;
            box.setAttribute('data-skylark-fit', key);
            var st = box.style;
            st.setProperty('position', 'fixed', 'important');
            st.setProperty('left', x + 'px', 'important');
            st.setProperty('top', y + 'px', 'important');
            st.setProperty('margin', '0', 'important');
            st.setProperty('transform-origin', '50% 50%', 'important');
            st.setProperty('transform', 'translate(-50%, -50%) scale(' + s + ')', 'important');
          };
          var queue = function() {
            if (queued) return;
            queued = true;
            window.requestAnimationFrame(fit);
          };
          new MutationObserver(queue).observe(document.body, {
            childList: true, subtree: true, attributes: true, attributeFilter: ['style']
          });
          if (window.visualViewport) {
            window.visualViewport.addEventListener('resize', queue);
            window.visualViewport.addEventListener('scroll', queue);
          }
          window.addEventListener('resize', queue);
          queue();
        }
    """.trimIndent()

    /** reCAPTCHA のトークンが入っているか（チェックが完了したか）を true / false で返す。 */
    val TOKEN_READY = """
        (function() {
          var t = document.getElementById('g-recaptcha-response');
          return !!(t && t.value);
        })();
    """.trimIndent()

    /**
     * サイトの「送信」ボタンを押す。`form.submit()` はサイトの submit ハンドラを飛ばすので使わない。
     * ウィジェットの textarea のトークンを、サイトが用意した hidden 欄にも写してから送る。
     */
    val SUBMIT = """
        (function() {
          var f = document.forms['codeform'];
          if (!f) return '$RESULT_NO_FORM';
          var t = document.getElementById('g-recaptcha-response');
          if (!t || !t.value) return '$RESULT_NO_TOKEN';
          var h = document.getElementById('g-recaptcha-response-input');
          if (h) h.value = t.value;
          var b = f.querySelector('input[type=submit], button[type=submit]');
          if (!b) return '$RESULT_NO_FORM';
          b.click();
          return '$RESULT_OK';
        })();
    """.trimIndent()

    const val OUTER_HTML = "document.documentElement.outerHTML"

    /** `evaluateJavascript` の戻り値（JSON）を文字列にする。文字列以外（null など）は null。 */
    fun decodeString(result: String?): String? {
        if (result.isNullOrBlank()) return null
        val element = runCatching { Json.parseToJsonElement(result) }.getOrNull() ?: return null
        return (element as? JsonPrimitive)?.takeIf { it.isString }?.content
    }

    private fun quote(value: String): String = JsonPrimitive(value).toString()

    private const val STYLE_ID = "skylark-recaptcha-fit"

    /** サイトの `viewport width=1024`。 */
    private const val PAGE_WIDTH_PX = 1024f

    /** reCAPTCHA のチェックボックス（通常サイズ）の大きさ。 */
    private const val ANCHOR_WIDTH_PX = 304f
    private const val ANCHOR_HEIGHT_PX = 78f

    /** チェックボックスの画面上での目標の幅。 */
    private const val ANCHOR_TARGET_DP = 300f

    /** 画像チャレンジが見えている範囲に占める割合。 */
    private const val CHALLENGE_FILL = 0.96f
}
