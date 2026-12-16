package app.skylark.wallet.ui.lookup

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.mozilla.javascript.Context
import java.util.Locale

class LookupScriptTest {

    @Test
    fun `fill splits code into three quoted parts`() {
        val script = LookupScript.fill("ABC123xyz", agree = true, viewWidthDp = PHONE_DP)
        assertTrue(script.contains("var parts = [\"ABC\",\"123\",\"xyz\"];"))
        assertTrue(script.contains("f.elements['code[' + i + ']']"))
    }

    @Test
    fun `fill checks agree only when agreed`() {
        assertTrue(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP).contains("if (agree && true)"))
        assertTrue(LookupScript.fill("ABC123XYZ", agree = false, viewWidthDp = PHONE_DP).contains("if (agree && false)"))
    }

    @Test
    fun `fill scrolls recaptcha widget into view`() {
        assertTrue(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP).contains("getElementById('charge-recaptcha')"))
    }

    @Test
    fun `fill marks found widget so stylesheet also applies to fallback element`() {
        val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP)
        assertTrue(script.contains("w.setAttribute('data-skylark-anchor', '');"))
        assertTrue(script.contains("[data-skylark-anchor]>div{transform:scale(var(--skylark-anchor-scale,1))!important;"))
        assertFalse(script.contains("#charge-recaptcha{"))
    }

    @Test
    fun `fill passes anchor scale and caps it by widget width in page`() {
        assertTrue(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = 1024f).contains("window.__skylarkSetAnchorScale(1.000);"))
        assertTrue(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP).contains("var room = a.clientWidth / inner.offsetWidth;"))
    }

    @Test
    fun `fill keeps lookup going when layout fix throws`() {
        val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP)
        val tryAt = script.indexOf("try {")
        val catchAt = script.indexOf("} catch (e) {}")
        val okAt = script.lastIndexOf("return 'ok';")
        assertTrue(tryAt in 0 until catchAt)
        assertTrue(catchAt < okAt)
    }

    @Test
    fun `fill fits recaptcha challenge into visual viewport`() {
        val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP)
        assertTrue(script.contains("iframe[src*=\"/recaptcha/\"][src*=\"/bframe\"]"))
        assertTrue(script.contains("window.visualViewport"))
        assertTrue(script.contains("st.setProperty('position', 'fixed', 'important');"))
        // reCAPTCHA が一部でも書き換えたら当て直すよう、書き込んだ cssText 全体と比べる
        assertTrue(script.contains("box.__skylarkFitCss === st.cssText"))
        // iframe は width/height 100% なので、外側の枠の大きさを吹き出し本体に指定する
        assertTrue(script.contains("parseFloat(holder.style.width)"))
        assertTrue(script.contains("st.setProperty('width', w + 'px', 'important');"))
        // 表示直後は transition で計算値が hidden のことがあるので、reCAPTCHA が書いた値で判断する
        assertTrue(script.contains("if (holder.style.visibility === 'hidden') return;"))
    }

    @Test
    fun `fill cancels site scale on challenge iframe only after fitting`() {
        val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP)
        assertTrue(script.contains("[data-skylark-challenge]>iframe{transform:none!important;}"))
        assertTrue(script.contains("box.setAttribute('data-skylark-challenge', '');"))
    }

    @Test
    fun `update anchor scale does nothing before fill installs it`() {
        assertEquals(
            "window.__skylarkSetAnchorScale && window.__skylarkSetAnchorScale(1.000);",
            LookupScript.updateAnchorScale(1024f),
        )
    }

    @Test
    fun `injected scripts are valid javascript`() {
        assertParses(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP))
        assertParses(LookupScript.fill("ABC123XYZ", agree = false, viewWidthDp = 1024f))
        assertParses(LookupScript.updateAnchorScale(PHONE_DP))
        assertParses(LookupScript.TOKEN_READY)
        assertParses(LookupScript.SUBMIT)
        assertParses(LookupScript.OUTER_HTML)
    }

    @Test
    fun `anchor scale makes checkbox about 300dp on phones`() {
        val scale = LookupScript.anchorScale(PHONE_DP)
        assertEquals(300f, 304f * scale * PHONE_DP / 1024f, 1f)
    }

    @Test
    fun `anchor scale is never below one`() {
        assertEquals(1f, LookupScript.anchorScale(1024f), 0f)
        assertEquals(1f, LookupScript.anchorScale(1600f), 0f)
    }

    @Test
    fun `anchor scale stays within ninety percent of page width`() {
        val max = 1024f * 0.9f / 304f
        assertEquals(max, LookupScript.anchorScale(240f), 0.0001f)
        assertEquals(max, LookupScript.anchorScale(0f), 0.0001f)
        assertTrue(304f * LookupScript.anchorScale(320f) <= 1024f * 0.9f + 0.01f)
    }

    @Test
    fun `anchor scale uses dot decimal regardless of locale`() {
        val original = Locale.getDefault()
        try {
            Locale.setDefault(Locale.GERMANY)
            val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP)
            assertTrue(Regex("__skylarkSetAnchorScale\\(\\d+\\.\\d{3}\\);").containsMatchIn(script))
            assertEquals(
                "window.__skylarkSetAnchorScale && window.__skylarkSetAnchorScale(1.000);",
                LookupScript.updateAnchorScale(1024f),
            )
        } finally {
            Locale.setDefault(original)
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun `fill rejects code that is not nine alphanumerics`() {
        LookupScript.fill("ABC'123XY", agree = true, viewWidthDp = PHONE_DP)
    }

    @Test(expected = IllegalArgumentException::class)
    fun `fill rejects short code`() {
        LookupScript.fill("12345678", agree = true, viewWidthDp = PHONE_DP)
    }

    @Test
    fun `submit clicks site button instead of form submit`() {
        assertTrue(LookupScript.SUBMIT.contains(".click()"))
        assertFalse(LookupScript.SUBMIT.contains("f.submit()"))
        assertTrue(LookupScript.SUBMIT.contains("getElementById('g-recaptcha-response-input')"))
    }

    @Test
    fun `token check returns only a boolean`() {
        assertTrue(LookupScript.TOKEN_READY.contains("return !!(t && t.value);"))
    }

    @Test
    fun `decodes evaluateJavascript string results`() {
        assertEquals("ok", LookupScript.decodeString("\"ok\""))
        assertEquals("<html>\n\"x\"</html>", LookupScript.decodeString("\"<html>\n\\\"x\\\"</html>\""))
        assertEquals("\u3042", LookupScript.decodeString("\"\u3042\""))
    }

    @Test
    fun `decode returns null for non string results`() {
        assertNull(LookupScript.decodeString(null))
        assertNull(LookupScript.decodeString(""))
        assertNull(LookupScript.decodeString("null"))
        assertNull(LookupScript.decodeString("true"))
        assertNull(LookupScript.decodeString("{\"a\":1}"))
        assertNull(LookupScript.decodeString("not json"))
    }

    /** 構文として正しい JavaScript か（実行はしない）。 */
    private fun assertParses(script: String) {
        val cx = Context.enter()
        try {
            cx.languageVersion = Context.VERSION_ES6
            cx.compileString(script, "injected.js", 1, null)
        } finally {
            Context.exit()
        }
    }

    private companion object {
        const val PHONE_DP = 392f
    }
}
