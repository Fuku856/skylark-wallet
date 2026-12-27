package app.skylark.wallet.ui.lookup

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LookupWebViewTest {

    @Test
    fun `maps rate limit and maintenance http errors`() {
        assertEquals(RefreshViewModel.PageProblem.RateLimited, LookupPageDriver.httpErrorProblem(403))
        assertEquals(RefreshViewModel.PageProblem.RateLimited, LookupPageDriver.httpErrorProblem(429))
        assertEquals(RefreshViewModel.PageProblem.Maintenance, LookupPageDriver.httpErrorProblem(503))
        assertNull(LookupPageDriver.httpErrorProblem(200))
        assertNull(LookupPageDriver.httpErrorProblem(404))
        assertNull(LookupPageDriver.httpErrorProblem(500))
    }

    @Test
    fun `skips same origin subresources only after submit`() {
        val barcodeUrl = "https://www.skylarkyutaiken.com/input/barcode?1234567890128"
        val recaptchaUrl = "https://www.google.com/recaptcha/enterprise.js"

        assertTrue(LookupPageDriver.shouldSkipSubresource(submitted = true, isForMainFrame = false, url = barcodeUrl))
        assertFalse(LookupPageDriver.shouldSkipSubresource(submitted = true, isForMainFrame = true, url = barcodeUrl))
        assertFalse(LookupPageDriver.shouldSkipSubresource(submitted = false, isForMainFrame = false, url = barcodeUrl))
        assertFalse(LookupPageDriver.shouldSkipSubresource(submitted = true, isForMainFrame = false, url = recaptchaUrl))
        assertFalse(LookupPageDriver.shouldSkipSubresource(submitted = true, isForMainFrame = false, url = null))
    }
}
