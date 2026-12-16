package app.skylark.wallet.ui.lookup

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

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
    fun `fill enlarges recaptcha anchor with stylesheet`() {
        val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = 1024f)
        assertTrue(script.contains("#charge-recaptcha>div{transform:scale(1.000)!important;"))
        assertTrue(script.contains("height:78.0px!important;"))
    }

    @Test
    fun `fill fits recaptcha challenge into visual viewport`() {
        val script = LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP)
        assertTrue(script.contains("iframe[src*=\"/recaptcha/\"][src*=\"/bframe\"]"))
        assertTrue(script.contains("window.visualViewport"))
        assertTrue(script.contains("st.setProperty('position', 'fixed', 'important');"))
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
    fun `anchor css uses dot decimal regardless of locale`() {
        val original = java.util.Locale.getDefault()
        try {
            java.util.Locale.setDefault(java.util.Locale.GERMANY)
            assertFalse(LookupScript.fill("ABC123XYZ", agree = true, viewWidthDp = PHONE_DP).contains(Regex("scale\\(\\d+,\\d")))
        } finally {
            java.util.Locale.setDefault(original)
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

    private companion object {
        const val PHONE_DP = 392f
    }
}
