package app.skylark.wallet.ui.lookup

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.mozilla.javascript.Context
import org.mozilla.javascript.Scriptable

/**
 * [LookupScript.fill] が入れる、reCAPTCHA の見た目を整えるスクリプトの動きを、仮の DOM（fake-dom.js）の上で確かめる。
 *
 * 仮の DOM は CSS を計算しないので、サイトの CSS（チャレンジの iframe の scale(1.5) など）との重なりや、実際の見た目は
 * 確かめられない。それらは、内蔵ブラウザなどで実際の入力画面をスマホの幅で開き、外側の枠に
 * `visibility: visible; width: 400px; height: 580px` を書いて、チャレンジが画面に収まるかを見る。
 */
class LookupFitScriptTest {

    private lateinit var cx: Context
    private lateinit var scope: Scriptable

    @Before
    fun setUp() {
        cx = Context.enter()
        cx.languageVersion = Context.VERSION_ES6
        scope = cx.initStandardObjects()
        val fakeDom = requireNotNull(javaClass.getResource("/lookup/fake-dom.js")).readText()
        cx.evaluateString(scope, fakeDom, "fake-dom.js", 1, null)
    }

    @After
    fun tearDown() {
        Context.exit()
    }

    private fun js(script: String): String = Context.toString(cx.evaluateString(scope, script, "test.js", 1, null))

    private fun fill(viewWidthDp: Float = PHONE_DP): String =
        js(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = viewWidthDp)).also { js("__flush()") }

    @Test
    fun `fill returns ok and settles`() {
        js("__setupPage()")
        assertEquals("ok", fill())
    }

    @Test
    fun `anchor scale is capped by widget width and sets reserved height`() {
        js("__setupPage()")
        fill()
        assertEquals("2.578", js("__anchor.style.getPropertyValue('--skylark-anchor-scale')"))
        assertEquals("202px", js("__anchor.style.getPropertyValue('--skylark-anchor-h')"))
    }

    @Test
    fun `anchor scale does not overflow narrow widget`() {
        js("__setupPage(); __anchor.clientWidth = 600")
        fill()
        assertEquals((600f / 304f).format(), js("__anchor.style.getPropertyValue('--skylark-anchor-scale')"))
    }

    @Test
    fun `anchor is scrolled to center again after first enlargement`() {
        js("__setupPage()")
        fill()
        // fill の時点で 1 回、拡大した後にもう 1 回
        assertEquals("2", js("String(__scrolls.length)"))
        js("window.__skylarkSetAnchorScale(2.0); __flush()")
        assertEquals("2", js("String(__scrolls.length)"))
    }

    @Test
    fun `anchor is not scrolled again after user touched the page`() {
        js("__setupPage(false)")
        fill()
        assertEquals("1", js("String(__scrolls.length)"))
        js("__fire('touchstart'); __anchorInner.offsetWidth = 304; __anchorInner.offsetHeight = 78; __notify(); __flush()")
        assertEquals("2.578", js("__anchor.style.getPropertyValue('--skylark-anchor-scale')"))
        assertEquals("1", js("String(__scrolls.length)"))
    }

    @Test
    fun `hidden challenge is left alone`() {
        js("__setupPage()")
        fill()
        assertEquals("relative", js("__box.style.position"))
        assertEquals("null", js("String(__box.getAttribute('data-skylark-challenge'))"))
    }

    @Test
    fun `shown challenge gets holder size and is centered in visual viewport`() {
        js("__setupPage()")
        fill()
        js("__showChallenge('400px', '580px'); __flush()")
        assertEquals("fixed", js("__box.style.position"))
        assertEquals("important", js("__box.style.getPropertyPriority('position')"))
        // iframe は width/height 100% なので、外側の枠の大きさを吹き出し本体に指定する（しないと 300x150 に縮む）
        assertEquals("400px", js("__box.style.width"))
        assertEquals("580px", js("__box.style.height"))
        assertEquals("512px", js("__box.style.left"))
        assertEquals("1107px", js("__box.style.top"))
        assertEquals("translate(-50%, -50%) scale(2.445)", js("__box.style.transform"))
        assertEquals("", js("__box.getAttribute('data-skylark-challenge')"))
        assertEquals("none", js("__arrows[0].style.display + ''"))
        assertEquals("none", js("__arrows[1].style.display"))
        assertEquals("transparent", js("__holder.style.getPropertyValue('background-color')"))
        assertFitsInViewport()
    }

    @Test
    fun `challenge is fitted while visibility transition is still running`() {
        // reCAPTCHA は visibility を transition 付きで切り替えるので、計算値がまだ hidden でも、書かれた値で判断する
        js("__setupPage(); __holder.computed.visibility = 'hidden'")
        fill()
        js("__showChallenge('400px', '580px'); __holder.computed.visibility = 'hidden'; __flush()")
        assertEquals("fixed", js("__box.style.position"))
    }

    @Test
    fun `challenge size written in percent uses actual holder size`() {
        js("__setupPage(); __holder.clientWidth = 400; __holder.clientHeight = 580")
        fill()
        js("__showChallenge('100%', '100%'); __flush()")
        assertEquals("400px", js("__box.style.width"))
        assertEquals("580px", js("__box.style.height"))
    }

    @Test
    fun `challenge position is corrected when fixed is not relative to viewport`() {
        js("__setupPage(); __box.rect = __fixedRect(__box, 0, 300)")
        fill()
        js("__showChallenge('400px', '580px'); __flush()")
        assertEquals("807px", js("__box.style.top"))
        assertFitsInViewport()
    }

    @Test
    fun `challenge is fitted again when recaptcha rewrites its position`() {
        js("__setupPage()")
        fill()
        js("__showChallenge('400px', '580px'); __flush()")
        js("__box.style.top = '5px'; __flush()")
        assertEquals("1107px", js("__box.style.top"))
        assertEquals("important", js("__box.style.getPropertyPriority('top')"))
    }

    @Test
    fun `challenge follows visual viewport when zoomed in`() {
        js("__setupPage()")
        fill()
        js("__showChallenge('400px', '580px'); __flush()")
        js(
            "visualViewport.width = 512; visualViewport.height = 1107; visualViewport.offsetLeft = 100; " +
                "visualViewport.offsetTop = 200; __fire('visualViewport.scroll'); __flush()",
        )
        assertEquals("356px", js("__box.style.left"))
        assertEquals("754px", js("__box.style.top"))
        assertFitsInViewport()
    }

    private fun assertFitsInViewport() {
        val fits = js(
            "(function() { var r = __box.getBoundingClientRect(), v = visualViewport;" +
                " return r.left >= v.offsetLeft && r.top >= v.offsetTop &&" +
                " r.right <= v.offsetLeft + v.width && r.bottom <= v.offsetTop + v.height; })()",
        )
        assertTrue("challenge does not fit in visual viewport", fits == "true")
    }

    private fun Float.format(): String = String.format(java.util.Locale.ROOT, "%.3f", this)

    private companion object {
        const val PHONE_DP = 392f
    }
}
