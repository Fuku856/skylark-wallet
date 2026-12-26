package app.skylark.wallet.domain.model

import java.text.Normalizer

/**
 * 任意のテキスト（メール本文・メモ・Webコピーなど）から9桁のご優待番号候補を抽出する。
 */
object CodeExtractor {

    const val MAX_INPUT_LENGTH = 100_000
    const val MAX_RESULTS = 100

    private val DASHES = Regex("[\\u2010-\\u2015\\u2212\\u30FC\\uFF0D]")
    private val URL = Regex("https?://\\S+", RegexOption.IGNORE_CASE)

    /** 3文字ずつハイフンで区切られた形式（例: ABC-123-XYZ）。 */
    private val HYPHEN_9 = Regex(
        "(?<![0-9A-Za-z-])([0-9A-Za-z]{3})-([0-9A-Za-z]{3})-([0-9A-Za-z]{3})(?![0-9A-Za-z-])",
    )

    /** 3文字ずつ水平空白で区切られた形式（例: ABC 123 XYZ）。 */
    private val SPACE_9 = Regex(
        "(?<![0-9A-Za-z-])([0-9A-Za-z]{3})[ \\t]+([0-9A-Za-z]{3})[ \\t]+([0-9A-Za-z]{3})(?![0-9A-Za-z-])",
    )

    /** 区切り無しの連続9桁形式（英単語誤検出を防ぐため数字を1文字以上含むもののみ採用）。 */
    private val PLAIN_9 = Regex("(?<![0-9A-Za-z-])([0-9A-Za-z]{9})(?![0-9A-Za-z-])")

    private data class Candidate(val start: Int, val end: Int, val code: String)

    /**
     * [raw] からご優待番号候補を出現順・重複排除で抽出する。
     * 返す要素はすべて [CodeNormalizer.isValid] を満たす。
     */
    fun extract(raw: String): List<String> {
        if (raw.isBlank()) return emptyList()
        val normalized = Normalizer.normalize(raw.take(MAX_INPUT_LENGTH), Normalizer.Form.NFKC)
            .replace(DASHES, "-")
            .replace(URL, " ")

        val formatted = (HYPHEN_9.findAll(normalized) + SPACE_9.findAll(normalized)).mapNotNull { match ->
            val code = match.groupValues[1] + match.groupValues[2] + match.groupValues[3]
            if (CodeNormalizer.isValid(code)) {
                Candidate(match.range.first, match.range.last, code)
            } else {
                null
            }
        }.toList()

        val plain = PLAIN_9.findAll(normalized).mapNotNull { match ->
            val code = match.groupValues[1]
            val start = match.range.first
            val end = match.range.last
            val overlapsFormatted = formatted.any { start <= it.end && end >= it.start }
            if (!overlapsFormatted && code.any { it in '0'..'9' } && CodeNormalizer.isValid(code)) {
                Candidate(start, end, code)
            } else {
                null
            }
        }.toList()

        val seen = LinkedHashSet<String>()
        for (candidate in (formatted + plain).sortedBy { it.start }) {
            if (seen.size >= MAX_RESULTS) break
            seen.add(candidate.code)
        }
        return seen.toList()
    }
}
