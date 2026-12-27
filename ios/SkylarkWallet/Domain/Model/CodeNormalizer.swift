import Foundation

/// 9桁のご優待番号の正規化と検証。
public enum CodeNormalizer {
    public static let codeLength = 9

    /// 全角を半角にし、ハイフン・空白などの英数字以外を取り除く。
    /// 大文字・小文字はサイトでの扱いが不明なため変えない。
    public static func normalize(_ raw: String) -> String {
        let nfkc = raw.precomposedStringWithCompatibilityMapping
        return String(nfkc.filter { isAsciiAlnum($0) })
    }

    public static func isValid(_ code: String) -> Bool {
        code.count == codeLength && code.allSatisfy { isAsciiAlnum($0) }
    }

    /// サイトの3つの入力欄に合わせて3文字ずつに分ける。
    public static func split(_ code: String) -> [String]? {
        guard isValid(code) else { return nil }
        let chars = Array(code)
        return [
            String(chars[0..<3]),
            String(chars[3..<6]),
            String(chars[6..<9]),
        ]
    }

    public static func isAsciiDigit(_ c: Character) -> Bool {
        guard let scalar = c.asciiValue else { return false }
        return scalar >= 0x30 && scalar <= 0x39
    }

    public static func isAsciiAlnum(_ c: Character) -> Bool {
        guard let scalar = c.asciiValue else { return false }
        return (scalar >= 0x30 && scalar <= 0x39)
            || (scalar >= 0x41 && scalar <= 0x5A)
            || (scalar >= 0x61 && scalar <= 0x7A)
    }
}
