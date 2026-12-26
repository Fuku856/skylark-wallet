package app.skylark.wallet.domain.model

import java.text.Normalizer

/**
 * 任意のテキスト（メール本文・メモ・Webコピーなど）から9桁のご優待番号候補を抽出する。
 */
object CodeExtractor {

    const val MAX_INPUT_LENGTH = 100_000

    /**
     * 英数字に挟まれたハイフン類。長音「ー」もハイフンの代わりに使われることがあるが、
     * 「ナンバーABC…」のような語尾の長音まで変えると直後の番号を拾えなくなるため、前後が英数字のときだけ対象にする。
     */
    private val DASHES = Regex("(?<=[0-9A-Za-z])[\\u2010-\\u2015\\u2212\\u30FC](?=[0-9A-Za-z])")

    /**
     * URL に使える ASCII の範囲だけを対象にする（閉じ括弧などは URL の終わりとみなす）。
     * 日本語の文では URL の直後に空白なしで文が続くことがあり、空白までを URL とすると番号まで消えてしまう。
     */
    private val URL = Regex("https?://[\\x21-\\x7E&&[^)\"<>\\]]]+", RegexOption.IGNORE_CASE)

    /** 3文字ずつハイフンで区切られた形式（例: ABC-123-XYZ）。 */
    private val HYPHEN_9 = Regex(
        "(?<![0-9A-Za-z-])([0-9A-Za-z]{3})-([0-9A-Za-z]{3})-([0-9A-Za-z]{3})(?![0-9A-Za-z-])",
    )

    /** 空白区切りの形式（例: ABC 123 XYZ）を組み立てるための、3文字の語。 */
    private val TOKEN_3 = Regex("(?<![0-9A-Za-z-])[0-9A-Za-z]{3}(?![0-9A-Za-z-])")

    /** 区切り無しの連続9桁形式。 */
    private val PLAIN_9 = Regex("(?<![0-9A-Za-z-])([0-9A-Za-z]{9})(?![0-9A-Za-z-])")

    private data class Candidate(val start: Int, val end: Int, val code: String)

    /**
     * [raw] からご優待番号候補を出現順・重複排除で抽出する。
     * 返す要素はすべて [CodeNormalizer.isValid] を満たす。
     */
    fun extract(raw: String): List<String> {
        if (raw.isBlank()) return emptyList()
        // 全角の「：」や「）」を半角にすると URL の一部に見えてしまうので、正規化より先に URL を除く
        val withoutUrls = raw.take(MAX_INPUT_LENGTH).replace(URL, " ")
        val normalized = Normalizer.normalize(withoutUrls, Normalizer.Form.NFKC).replace(DASHES, "-")

        val hyphenated = HYPHEN_9.findAll(normalized).mapNotNull { match ->
            val code = match.groupValues[1] + match.groupValues[2] + match.groupValues[3]
            if (isCandidate(code)) Candidate(match.range.first, match.range.last, code) else null
        }.toList()
        val formatted = hyphenated + extractSpaced(normalized)

        val plain = PLAIN_9.findAll(normalized).mapNotNull { match ->
            val code = match.groupValues[1]
            val start = match.range.first
            val end = match.range.last
            val overlapsFormatted = formatted.any { start <= it.end && end >= it.start }
            if (!overlapsFormatted && isCandidate(code)) {
                Candidate(start, end, code)
            } else {
                null
            }
        }.toList()

        val seen = LinkedHashSet<String>()
        for (candidate in (formatted + plain).sortedBy { it.start }) {
            seen.add(candidate.code)
        }
        return seen.toList()
    }

    /** 英単語の誤検出を防ぐため、どの形式でも数字を1文字以上含むものだけを採用する。 */
    private fun isCandidate(code: String): Boolean = code.any { it in '0'..'9' } && CodeNormalizer.isValid(code)

    /** 水平空白だけで隣り合う3文字の語をひと続きにまとめ、それぞれから番号を取り出す。 */
    private fun extractSpaced(text: String): List<Candidate> {
        val result = mutableListOf<Candidate>()
        val run = mutableListOf<MatchResult>()
        for (token in TOKEN_3.findAll(text)) {
            val previous = run.lastOrNull()
            val adjacent = previous != null &&
                (previous.range.last + 1 until token.range.first).all { text[it] == ' ' || text[it] == '\t' }
            if (!adjacent) {
                result += splitRun(run)
                run.clear()
            }
            run += token
        }
        result += splitRun(run)
        return result
    }

    /**
     * ひと続きの語を番号に分ける。先頭から3語ずつですべて番号になればそのまま採用する。
     * 前後や間に普通の単語が混ざる場合（例: the ABC 123 XYZ）は、大文字・小文字がそろった組を優先し、
     * 合計点が最も高くなる分け方を選ぶ。
     */
    private fun splitRun(run: List<MatchResult>): List<Candidate> {
        if (run.size < 3) return emptyList()
        val windows = (0..run.size - 3).map { start ->
            val code = run[start].value + run[start + 1].value + run[start + 2].value
            if (isCandidate(code)) Candidate(run[start].range.first, run[start + 2].range.last, code) else null
        }
        val chunks = windows.filterIndexed { index, _ -> index % 3 == 0 }
        if (run.size % 3 == 0 && chunks.all { it != null }) return chunks.filterNotNull()

        // best[i] は i 語目以降から取れる最高点
        val best = IntArray(run.size + 1)
        fun scoreAt(start: Int): Int = windows.getOrNull(start)?.let { score(it.code) + best[start + 3] } ?: 0
        for (start in windows.indices.reversed()) best[start] = maxOf(best[start + 1], scoreAt(start))

        val result = mutableListOf<Candidate>()
        var index = 0
        while (index < windows.size) {
            val window = windows[index]
            // 同点なら後ろを選ぶ（見出しの単語は番号の前に付くことが多いため）
            if (window != null && scoreAt(index) > best[index + 1]) {
                result += window
                index += 3
            } else {
                index++
            }
        }
        return result
    }

    private fun score(code: String): Int =
        if (code.any { it in 'a'..'z' } && code.any { it in 'A'..'Z' }) 1 else 3
}
