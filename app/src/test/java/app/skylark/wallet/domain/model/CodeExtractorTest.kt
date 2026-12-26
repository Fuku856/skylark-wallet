package app.skylark.wallet.domain.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CodeExtractorTest {

    @Test
    fun `extracts hyphen space and fullwidth formatted codes`() {
        val text = """
            1枚目: ABC-123-XYZ
            2枚目: def 456 uvw
            3枚目: ＡＢ１－ＣＤ２－ＥＦ３
            4枚目: 987‐654ー321
        """.trimIndent()

        assertEquals(
            listOf("ABC123XYZ", "def456uvw", "AB1CD2EF3", "987654321"),
            CodeExtractor.extract(text),
        )
    }

    @Test
    fun `extracts plain nine char codes with digits and ignores pure words`() {
        val text = "copyright available ABC123XYZ 123456789 important"
        assertEquals(listOf("ABC123XYZ", "123456789"), CodeExtractor.extract(text))
    }

    @Test
    fun `ignores urls phone numbers and dates`() {
        val text = """
            詳細: https://example.com/ABC123XYZ/page?code=999888777
            お問い合わせ: 0570-550-098 / 090-1234-5678
            発行日: 2026-12-26
            ご優待番号: Z1Y-2X3-W4V
        """.trimIndent()

        assertEquals(listOf("Z1Y2X3W4V"), CodeExtractor.extract(text))
    }

    @Test
    fun `keeps first occurrence order and removes duplicates`() {
        val text = "BBB-222-CCC AAA-111-DDD BBB-222-CCC AAA111DDD"
        assertEquals(listOf("BBB222CCC", "AAA111DDD"), CodeExtractor.extract(text))
    }

    @Test
    fun `ignores longer alphanumeric tokens`() {
        val text = "ORDER123456789 ABCD-123-EFG 123-456-7890"
        assertTrue(CodeExtractor.extract(text).isEmpty())
    }

    @Test
    fun `ignores mixed hyphen and space separators across adjacent tokens`() {
        assertTrue(CodeExtractor.extract("EFG 123-456").isEmpty())
        assertTrue(CodeExtractor.extract("123-456 EFG").isEmpty())
    }

    @Test
    fun `returns every code without a limit`() {
        val uniqueInput = (0..119).joinToString("\n") { index ->
            val n = "%09d".format(index)
            "${n.substring(0, 3)}-${n.substring(3, 6)}-${n.substring(6, 9)}"
        }
        assertEquals(120, CodeExtractor.extract(uniqueInput).size)
    }

    @Test
    fun `ignores three letter words without digits`() {
        assertTrue(CodeExtractor.extract("How are you").isEmpty())
        assertTrue(CodeExtractor.extract("the-new-app").isEmpty())
    }

    @Test
    fun `finds spaced codes next to three letter words`() {
        assertEquals(listOf("ABC123XYZ"), CodeExtractor.extract("the ABC 123 XYZ"))
        assertEquals(listOf("ABC123XYZ"), CodeExtractor.extract("ABC 123 XYZ for you"))
        assertEquals(listOf("ABC123XYZ"), CodeExtractor.extract("the new ABC 123 XYZ for"))
        assertEquals(
            listOf("ABC123XYZ", "DEF456UVW"),
            CodeExtractor.extract("ABC 123 XYZ and DEF 456 UVW"),
        )
    }

    @Test
    fun `splits consecutive spaced codes on one line`() {
        assertEquals(
            listOf("aB1cD2eF3", "GHI456JKL"),
            CodeExtractor.extract("aB1 cD2 eF3 GHI 456 JKL"),
        )
    }

    @Test
    fun `extracts codes right after a long vowel mark`() {
        assertEquals(listOf("ABC123XYZ"), CodeExtractor.extract("クーポンナンバーABC-123-XYZ"))
        assertEquals(listOf("ABC123XYZ"), CodeExtractor.extract("ナンバーABC123XYZ"))
        assertEquals(listOf("ABC123XYZ"), CodeExtractor.extract("ナンバーABC 123 XYZ"))
    }

    @Test
    fun `keeps codes that follow a url without a space`() {
        val expected = listOf("ABC123XYZ")
        assertEquals(expected, CodeExtractor.extract("詳細（https://example.com/foo）ABC-123-XYZ"))
        assertEquals(expected, CodeExtractor.extract("https://www.skylarkyutaiken.com/ご優待番号:ABC-123-XYZ"))
        assertEquals(expected, CodeExtractor.extract("https://example.com/foo：ABC-123-XYZ"))
    }

    @Test
    fun `returns empty list for blank text`() {
        assertTrue(CodeExtractor.extract("").isEmpty())
        assertTrue(CodeExtractor.extract("   \n\t ").isEmpty())
    }
}
