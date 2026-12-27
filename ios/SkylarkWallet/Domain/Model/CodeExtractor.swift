import Foundation

/// 任意のテキスト（メール本文・メモ・Webコピーなど）から9桁のご優待番号候補を抽出する。
public enum CodeExtractor {
    public static let maxInputLength = 100_000

    private static let urlRegex = try! NSRegularExpression(
        pattern: "https?://[\\x21-\\x28\\x2A-\\x3B\\x3D\\x3F-\\x5C\\x5E-\\x7E]+",
        options: [.caseInsensitive]
    )
    private static let dashesRegex = try! NSRegularExpression(
        pattern: "(?<=[0-9A-Za-z])[\\u{2010}-\\u{2015}\\u{2212}\\u{30FC}](?=[0-9A-Za-z])"
    )
    private static let hyphen9Regex = try! NSRegularExpression(
        pattern: "(?<![0-9A-Za-z-])([0-9A-Za-z]{3})-([0-9A-Za-z]{3})-([0-9A-Za-z]{3})(?![0-9A-Za-z-])"
    )
    private static let token3Regex = try! NSRegularExpression(
        pattern: "(?<![0-9A-Za-z-])[0-9A-Za-z]{3}(?![0-9A-Za-z-])"
    )
    private static let plain9Regex = try! NSRegularExpression(
        pattern: "(?<![0-9A-Za-z-])([0-9A-Za-z]{9})(?![0-9A-Za-z-])"
    )

    private struct Candidate {
        let start: Int // UTF-16 offset
        let end: Int   // UTF-16 inclusive end
        let code: String
    }

    private struct TokenMatch {
        let start: Int
        let end: Int // inclusive
        let value: String
    }

    /// raw からご優待番号候補を出現順・重複排除で抽出する。
    /// 返す要素はすべて CodeNormalizer.isValid を満たす。
    public static func extract(_ raw: String) -> [String] {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return []
        }

        // 全角の「：」や「）」を半角にすると URL の一部に見えてしまうので、正規化より先に URL を除く
        let limited = raw.count > maxInputLength ? String(raw.prefix(maxInputLength)) : raw
        let withoutUrls = replace(urlRegex, in: limited, with: " ")
        let nfkc = withoutUrls.precomposedStringWithCompatibilityMapping
        let normalized = replace(dashesRegex, in: nfkc, with: "-")
        let ns = normalized as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        var hyphenated: [Candidate] = []
        for match in hyphen9Regex.matches(in: normalized, range: fullRange) {
            let code = ns.substring(with: match.range(at: 1))
                + ns.substring(with: match.range(at: 2))
                + ns.substring(with: match.range(at: 3))
            if isCandidate(code) {
                hyphenated.append(
                    Candidate(
                        start: match.range.location,
                        end: match.range.location + match.range.length - 1,
                        code: code
                    )
                )
            }
        }

        let spaced = extractSpaced(ns: ns, fullRange: fullRange)
        let formatted = hyphenated + spaced

        var plain: [Candidate] = []
        for match in plain9Regex.matches(in: normalized, range: fullRange) {
            let code = ns.substring(with: match.range(at: 1))
            let start = match.range.location
            let end = match.range.location + match.range.length - 1
            let overlapsFormatted = formatted.contains { start <= $0.end && end >= $0.start }
            if !overlapsFormatted && isCandidate(code) {
                plain.append(Candidate(start: start, end: end, code: code))
            }
        }

        var seen = Set<String>()
        var result: [String] = []
        for candidate in (formatted + plain).sorted(by: { $0.start < $1.start }) {
            if seen.insert(candidate.code).inserted {
                result.append(candidate.code)
            }
        }
        return result
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    /// 英単語の誤検出を防ぐため、どの形式でも数字を1文字以上含むものだけを採用する。
    private static func isCandidate(_ code: String) -> Bool {
        code.contains(where: { CodeNormalizer.isAsciiDigit($0) }) && CodeNormalizer.isValid(code)
    }

    /// 水平空白だけで隣り合う3文字の語をひと続きにまとめ、それぞれから番号を取り出す。
    private static func extractSpaced(ns: NSString, fullRange: NSRange) -> [Candidate] {
        var result: [Candidate] = []
        var run: [TokenMatch] = []
        let matches = token3Regex.matches(in: ns as String, range: fullRange)

        for match in matches {
            let start = match.range.location
            let end = match.range.location + match.range.length - 1
            let value = ns.substring(with: match.range)
            if let previous = run.last {
                var allHorizontalSpaces = true
                for idx in (previous.end + 1)..<start {
                    let ch = ns.character(at: idx)
                    if ch != 0x20 && ch != 0x09 {
                        allHorizontalSpaces = false
                        break
                    }
                }
                if !allHorizontalSpaces {
                    result.append(contentsOf: splitRun(run))
                    run.removeAll(keepingCapacity: true)
                }
            }
            run.append(TokenMatch(start: start, end: end, value: value))
        }
        result.append(contentsOf: splitRun(run))
        return result
    }

    /// ひと続きの語を番号に分ける。先頭から3語ずつですべて番号になればそのまま採用する。
    /// 前後や間に普通の単語が混ざる場合（例: the ABC 123 XYZ）は、大文字・小文字がそろった組を優先し、
    /// 合計点が最も高くなる分け方を選ぶ。
    private static func splitRun(_ run: [TokenMatch]) -> [Candidate] {
        guard run.count >= 3 else { return [] }
        let windowCount = run.count - 2
        let windows: [Candidate?] = (0..<windowCount).map { start in
            let code = run[start].value + run[start + 1].value + run[start + 2].value
            return isCandidate(code)
                ? Candidate(start: run[start].start, end: run[start + 2].end, code: code)
                : nil
        }

        if run.count % 3 == 0 {
            var chunks: [Candidate] = []
            chunks.reserveCapacity(run.count / 3)
            var allValid = true
            var idx = 0
            while idx < windowCount {
                if let candidate = windows[idx] {
                    chunks.append(candidate)
                } else {
                    allValid = false
                    break
                }
                idx += 3
            }
            if allValid { return chunks }
        }

        // best[i] は i 語目以降から取れる最高点
        var best = Array(repeating: 0, count: run.count + 1)
        func scoreAt(_ start: Int) -> Int {
            guard start < windows.count, let w = windows[start] else { return 0 }
            return score(w.code) + best[start + 3]
        }
        for start in stride(from: windowCount - 1, through: 0, by: -1) {
            best[start] = max(best[start + 1], scoreAt(start))
        }

        var result: [Candidate] = []
        var index = 0
        while index < windowCount {
            if let window = windows[index], scoreAt(index) > best[index + 1] {
                result.append(window)
                index += 3
            } else {
                index += 1
            }
        }
        return result
    }

    private static func score(_ code: String) -> Int {
        let hasLower = code.contains(where: { $0.isASCII && $0.isLowercase })
        let hasUpper = code.contains(where: { $0.isASCII && $0.isUppercase })
        return (hasLower && hasUpper) ? 1 : 3
    }
}
