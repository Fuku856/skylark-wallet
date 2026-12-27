import Foundation

/// 券のメモ（1行の任意テキスト）の整形。
public enum MemoNormalizer {
    public static let maxLength = 40

    private static let controlRegex = try! NSRegularExpression(
        pattern: "[\\x00-\\x1F\\x7F\\u{0085}\\u{2028}\\u{2029}]"
    )
    private static let spacesRegex = try! NSRegularExpression(pattern: "\\s+")

    /// 入力中のテキストを整える。貼り付けやキーボードの候補で入った改行・制御文字を空白にし、長さを切る。
    /// 入力途中の空白は残す（単語の区切りを打てなくならないように）。
    public static func sanitizeInput(_ raw: String) -> String {
        let range = NSRange(raw.startIndex..., in: raw)
        let replaced = controlRegex.stringByReplacingMatches(in: raw, range: range, withTemplate: " ")
        if replaced.count <= maxLength {
            return replaced
        }
        return String(replaced.prefix(maxLength))
    }

    /// 保存する値。sanitizeInput に加え、連続した空白をまとめて前後の空白を取り除く。
    public static func normalize(_ raw: String) -> String {
        let sanitized = sanitizeInput(raw)
        let range = NSRange(sanitized.startIndex..., in: sanitized)
        let collapsed = spacesRegex.stringByReplacingMatches(in: sanitized, range: range, withTemplate: " ")
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
