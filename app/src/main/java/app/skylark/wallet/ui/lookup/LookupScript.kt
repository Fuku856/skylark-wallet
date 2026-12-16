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

    /** 位置合わせした画像チャレンジの吹き出しに付ける印。 */
    private const val CHALLENGE_ATTR = "data-skylark-challenge"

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
     *
     * サイトの CSS もチェックボックスを `scale(2)`、画像チャレンジの iframe を `scale(1.5)` にしている。チェックボックスは
     * こちらの倍率で置き換え、画像チャレンジは位置合わせした吹き出し（[CHALLENGE_ATTR]）の中でだけ等倍に戻す
     * （戻さないと、こちらの倍率に 1.5 倍が重なって画面からはみ出す）。
     */
    private const val ANCHOR_CSS =
        "[$ANCHOR_ATTR]{display:block!important;height:var(--skylark-anchor-h,auto)!important;}" +
            "[$ANCHOR_ATTR]>div{transform:scale(var(--skylark-anchor-scale,1))!important;" +
            "transform-origin:50% 0!important;margin-left:auto!important;margin-right:auto!important;}" +
            "[$CHALLENGE_ATTR]>iframe{transform:none!important;}"

    /**
     * 文書ごとに 1 回だけ、reCAPTCHA の見た目を整える仕組みを入れる。
     *
     * - チェックボックス: [ANCHOR_ATTR] を付けた枠の中の描画（div）を `window.__skylarkSetAnchorScale` で決めた倍率に
     *   拡大する。倍率は枠の幅に収まるよう抑え（はみ出すと左端のチェック欄に触れなくなる）、高さは描画の実寸から決める。
     * - 画像チャレンジ（bframe の iframe）: reCAPTCHA はチェックボックスの位置を基準にページ内へ置くので、そのままだと
     *   画面の外へはみ出すことがある。表示中は、iframe の親（吹き出し本体）を、外側の枠と同じ大きさにして、
     *   見えている範囲（visualViewport）の中央へ、収まる倍率で固定する。外側の枠は表示・非表示の切り替えと
     *   外側をタップすると閉じる全面の膜（fixed）のために残し、白地・枠線・影だけ吹き出し本体へ移す。
     *   的外れな位置に残る吹き出しの矢印（absolute の兄弟要素）は隠す。
     *
     * 置いた後は実際の位置（getBoundingClientRect）を測り、ずれていれば補正する。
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
          var touched = false;
          window.addEventListener('touchstart', function() { touched = true; }, true);
          var setVar = function(el, name, value) {
            if (el.style.getPropertyValue(name) !== value) el.style.setProperty(name, value);
          };
          var px = function(value) {
            return /px$/.test(value || '') ? parseFloat(value) : NaN;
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
            // fill の時点ではまだ拡大前なので、初めて拡大したときにもう一度中央へ出す（利用者が触った後は動かさない）
            if (!a.__skylarkScrolled) {
              a.__skylarkScrolled = true;
              if (!touched) a.scrollIntoView({ block: 'center', inline: 'nearest' });
            }
          };
          var fitChallenge = function() {
            var frame = document.querySelector('iframe[src*="/recaptcha/"][src*="/bframe"]');
            var box = frame && frame.parentElement;
            var holder = box && box.parentElement;
            if (!holder || holder === document.body || holder === document.documentElement) return;
            // 表示の切り替えは transition 付きなので、計算値ではなく reCAPTCHA が書いた値で判断する
            // （表示した直後の計算値はまだ hidden のことがあり、その後は style が変わらず置き直されない）
            if (holder.style.visibility === 'hidden') return;
            // iframe は width/height 100% で、大きさは外側の枠（holder）に reCAPTCHA が指定する。吹き出し本体（box）を
            // fixed にすると枠の大きさが届かなくなる（iframe が既定の 300x150 に縮む）ので、同じ大きさを box に指定する
            // px 以外（% など）で書かれていたら、枠の実際の大きさを使う
            var hs = holder.style;
            var w = px(hs.width), h = px(hs.height);
            if (!(w > 0 && h > 0) && hs.width && hs.height) { w = holder.clientWidth; h = holder.clientHeight; }
            if (!(w > 0 && h > 0) && !box.__skylarkFitKey) { w = box.offsetWidth; h = box.offsetHeight; }
            if (!(w > 0 && h > 0)) { w = box.__skylarkFitW; h = box.__skylarkFitH; }
            if (!(w > 0 && h > 0)) return;
            for (var c = holder.firstElementChild; c; c = c.nextElementSibling) {
              if (c === box || c.querySelector('iframe') || c.style.display === 'none') continue;
              if (window.getComputedStyle(c).position === 'absolute') c.style.setProperty('display', 'none', 'important');
            }
            var vv = window.visualViewport;
            var vw = vv ? vv.width : window.innerWidth;
            var vh = vv ? vv.height : window.innerHeight;
            var x = Math.round((vv ? vv.offsetLeft : 0) + vw / 2);
            var y = Math.round((vv ? vv.offsetTop : 0) + vh / 2);
            var s = (Math.min(vw * $CHALLENGE_FILL / (w + 2), vh * $CHALLENGE_FILL / (h + 2))).toFixed(3);
            var key = [w, h, x, y, s].join(',');
            var st = box.style;
            if (box.__skylarkFitKey === key && box.__skylarkFitCss === st.cssText && holder.__skylarkFitCss === hs.cssText) return;
            box.setAttribute('$CHALLENGE_ATTR', '');
            st.setProperty('position', 'fixed', 'important');
            st.setProperty('left', x + 'px', 'important');
            st.setProperty('top', y + 'px', 'important');
            st.setProperty('width', w + 'px', 'important');
            st.setProperty('height', h + 'px', 'important');
            st.setProperty('margin', '0', 'important');
            st.setProperty('box-sizing', 'content-box', 'important');
            st.setProperty('transform-origin', '50% 50%', 'important');
            st.setProperty('transform', 'translate(-50%, -50%) scale(' + s + ')', 'important');
            // 白地・枠線・影は外側の枠に付いているので box に移し、元の位置に空の枠が残らないようにする
            st.setProperty('background-color', '#fff', 'important');
            st.setProperty('border', '1px solid #ccc', 'important');
            st.setProperty('box-shadow', 'rgba(0, 0, 0, 0.2) 2px 2px 3px', 'important');
            hs.setProperty('background-color', 'transparent', 'important');
            hs.setProperty('border-color', 'transparent', 'important');
            hs.setProperty('box-shadow', 'none', 'important');
            // fixed の基準が画面でない（祖先に transform などが付いた）と位置がずれるので、実際の位置を測って補正する
            var r = box.getBoundingClientRect();
            var dx = x - (r.left + r.right) / 2, dy = y - (r.top + r.bottom) / 2;
            if (Math.abs(dx) > 1 || Math.abs(dy) > 1) {
              st.setProperty('left', Math.round(x + dx) + 'px', 'important');
              st.setProperty('top', Math.round(y + dy) + 'px', 'important');
            }
            box.__skylarkFitKey = key;
            box.__skylarkFitW = w;
            box.__skylarkFitH = h;
            box.__skylarkFitCss = st.cssText;
            holder.__skylarkFitCss = hs.cssText;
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
