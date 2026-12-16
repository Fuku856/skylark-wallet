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

    /** チェックボックスの枠に付ける印。CSS はこの印を目印にする（サイトの id が変わってもフォールバックの要素に当たる）。 */
    private const val ANCHOR_ATTR = "data-skylark-anchor"

    /** サイトの `viewport width=1024`。 */
    private const val PAGE_WIDTH_PX = 1024f

    /** reCAPTCHA のチェックボックス（通常サイズ）の幅。 */
    private const val ANCHOR_WIDTH_PX = 304f

    /** チェックボックスの画面上での目標の幅。 */
    private const val ANCHOR_TARGET_DP = 300f

    /** 画像チャレンジが見えている範囲に占める割合。 */
    private const val CHALLENGE_FILL = 0.96f

    /**
     * ご優待番号を3つの欄に入れ、[agree] なら規約に同意し、reCAPTCHA の枠を画面の中央に出す。
     * 9桁として正しくない番号は例外にする。
     *
     * ページは 1024 幅を画面の幅（[viewWidthDp]）に縮小して表示するので、reCAPTCHA のチェックボックスを拡大し、
     * 画像チャレンジは見えている範囲の中央に収まる大きさで固定する（[INSTALL_FIT]）。見た目の補正で例外が出ても、
     * 入力は済んでいるので照会は続ける。
     */
    fun fill(code9: String, agree: Boolean, viewWidthDp: Float): String {
        val parts = CodeNormalizer.split(code9).joinToString(",") { quote(it) }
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
              try {
                w.setAttribute('$ANCHOR_ATTR', '');
                $INSTALL_FIT
                window.__skylarkSetAnchorScale(${formatScale(anchorScale(viewWidthDp))});
              } catch (e) {}
              w.scrollIntoView({ block: 'center', inline: 'nearest' });
              return '$RESULT_OK';
            })();
        """.trimIndent()
    }

    /**
     * WebView の幅が変わったときに、チェックボックスの拡大率を入れ直す。入力画面で [fill] を実行した後にだけ効き、
     * それ以外のページでは何もしない。
     */
    fun updateAnchorScale(viewWidthDp: Float): String =
        "window.__skylarkSetAnchorScale && window.__skylarkSetAnchorScale(${formatScale(anchorScale(viewWidthDp))});"

    /**
     * チェックボックス（通常サイズの幅 [ANCHOR_WIDTH_PX]）の拡大率。1024 幅のページを [viewWidthDp] に縮めたとき、
     * 画面上でおよそ [ANCHOR_TARGET_DP] の幅になるようにする。等倍未満にはせず、ページ幅の 9 割を超えない。
     * ページ側では、さらに枠の幅に収まるよう抑える（[INSTALL_FIT]）。
     */
    fun anchorScale(viewWidthDp: Float): Float {
        val pageScale = viewWidthDp / PAGE_WIDTH_PX
        val max = PAGE_WIDTH_PX * 0.9f / ANCHOR_WIDTH_PX
        if (pageScale <= 0f || pageScale.isNaN()) return max
        return (ANCHOR_TARGET_DP / (ANCHOR_WIDTH_PX * pageScale)).coerceIn(1f, max)
    }

    private fun formatScale(scale: Float): String = String.format(Locale.ROOT, "%.3f", scale)

    /**
     * チェックボックスを拡大する CSS。reCAPTCHA は非同期に描画されるので、要素へ直接ではなくスタイルシートで当て、
     * 倍率と高さは CSS 変数で渡す。transform は場所を取らないので、枠の高さを拡大後に合わせて下の内容と重ならないようにする。
     */
    private const val ANCHOR_CSS =
        "[$ANCHOR_ATTR]{display:block!important;height:var(--skylark-anchor-h,auto)!important;}" +
            "[$ANCHOR_ATTR]>div{transform:scale(var(--skylark-anchor-scale,1))!important;" +
            "transform-origin:50% 0!important;margin-left:auto!important;margin-right:auto!important;}"

    /**
     * 文書ごとに 1 回だけ、reCAPTCHA の見た目を整える仕組みを入れる。
     *
     * - チェックボックス: [ANCHOR_ATTR] を付けた枠の中の描画（div）を `window.__skylarkSetAnchorScale` で決めた倍率に
     *   拡大する。倍率は枠の幅に収まるよう抑え（はみ出すと左端のチェック欄に触れなくなる）、高さは描画の実寸から決める。
     * - 画像チャレンジ（bframe の iframe）: reCAPTCHA はチェックボックスの位置を基準にページ内へ置くので、そのままだと
     *   画面の外へはみ出すことがある。iframe の親（吹き出し本体）を、見えている範囲（visualViewport）の中央へ、
     *   収まる大きさで固定する。表示・非表示を切り替える外側の要素と、外側をタップすると閉じる全面の膜（fixed）には
     *   触らず、的外れな位置に残る吹き出しの矢印（absolute の兄弟要素）は隠す。
     *
     * DOM の変化・ピンチズーム・スクロール・画面の大きさの変化のたびに置き直す。書き込んだ結果（cssText）を覚えておき、
     * 同じなら書かない（自分の書き込みで MutationObserver が回り続けないように）。reCAPTCHA が一部でも書き換えたら当て直す。
     */
    private val INSTALL_FIT = """
        if (!window.__skylarkFit) {
          window.__skylarkFit = true;
          var style = document.createElement('style');
          style.textContent = ${quote(ANCHOR_CSS)};
          (document.head || document.documentElement).appendChild(style);
          var anchorScale = 1;
          var setVar = function(el, name, value) {
            if (el.style.getPropertyValue(name) !== value) el.style.setProperty(name, value);
          };
          var fitAnchor = function() {
            var a = document.querySelector('[$ANCHOR_ATTR]');
            var inner = a && a.firstElementChild;
            while (inner && inner.tagName !== 'DIV') inner = inner.nextElementSibling;
            if (!inner || !inner.offsetWidth || !inner.offsetHeight) return;
            var room = a.clientWidth / inner.offsetWidth;
            var s = Math.max(1, Math.min(anchorScale, room > 0 ? room : anchorScale));
            setVar(a, '--skylark-anchor-scale', s.toFixed(3));
            setVar(a, '--skylark-anchor-h', Math.ceil(inner.offsetHeight * s) + 'px');
          };
          var fitChallenge = function() {
            var frame = document.querySelector('iframe[src*="/recaptcha/"][src*="/bframe"]');
            var box = frame && frame.parentElement;
            if (!box) return;
            var holder = box.parentElement;
            if (holder && holder !== document.body && holder !== document.documentElement) {
              for (var c = holder.firstElementChild; c; c = c.nextElementSibling) {
                if (c === box || c.querySelector('iframe') || c.style.display === 'none') continue;
                if (window.getComputedStyle(c).position === 'absolute') c.style.setProperty('display', 'none', 'important');
              }
            }
            var iw = frame.offsetWidth, ih = frame.offsetHeight;
            if (!iw || !ih) return;
            var vv = window.visualViewport;
            var vw = vv ? vv.width : window.innerWidth;
            var vh = vv ? vv.height : window.innerHeight;
            var x = Math.round((vv ? vv.offsetLeft : 0) + vw / 2);
            var y = Math.round((vv ? vv.offsetTop : 0) + vh / 2);
            var s = (Math.min(vw * $CHALLENGE_FILL / iw, vh * $CHALLENGE_FILL / ih)).toFixed(3);
            var key = [iw, ih, x, y, s].join(',');
            var st = box.style;
            if (box.__skylarkFitKey === key && box.__skylarkFitCss === st.cssText) return;
            st.setProperty('position', 'fixed', 'important');
            st.setProperty('left', x + 'px', 'important');
            st.setProperty('top', y + 'px', 'important');
            st.setProperty('margin', '0', 'important');
            st.setProperty('transform-origin', '50% 50%', 'important');
            st.setProperty('transform', 'translate(-50%, -50%) scale(' + s + ')', 'important');
            box.__skylarkFitKey = key;
            box.__skylarkFitCss = st.cssText;
          };
          var queued = false;
          var queue = function() {
            if (queued) return;
            queued = true;
            window.requestAnimationFrame(function() {
              queued = false;
              try { fitAnchor(); } catch (e) {}
              try { fitChallenge(); } catch (e) {}
            });
          };
          window.__skylarkSetAnchorScale = function(s) {
            anchorScale = s;
            queue();
          };
          new MutationObserver(queue).observe(document.body || document.documentElement, {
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
}
