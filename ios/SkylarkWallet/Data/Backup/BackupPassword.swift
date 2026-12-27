import Foundation
import Security

/// バックアップファイルを暗号化するパスワード。アプリが生成して利用者にメモしてもらう。
/// Crockford Base32 の20文字（約100bit）なので、ファイルが流出しても総当たりでは解けない。
public enum BackupPassword {
    public static let length = 20
    private static let groupSize = 4

    /// 読み間違えやすい I・L・O・U を除いた32文字。
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let alphabetSet = Set(alphabet)

    /// `XXXX-XXXX-XXXX-XXXX-XXXX` の形で返す。
    public static func generate() -> String {
        var chars: [Character] = []
        chars.reserveCapacity(length)
        var randomBytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &randomBytes)
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed")
        for b in randomBytes {
            chars.append(alphabet[Int(b) % alphabet.count])
        }
        var groups: [String] = []
        groups.reserveCapacity(length / groupSize)
        var index = 0
        while index < chars.count {
            groups.append(String(chars[index..<min(index + groupSize, chars.count)]))
            index += groupSize
        }
        return groups.joined(separator: "-")
    }

    /// 入力されたパスワードを生成時の形（区切りなし・大文字）にそろえる。
    /// 全角・小文字・ハイフンや空白の有無を吸収し、O は 0、I と L は 1 として読む。
    public static func normalize(_ input: String) -> String {
        let upper = input.precomposedStringWithCompatibilityMapping.uppercased()
        var out = ""
        out.reserveCapacity(upper.count)
        for ch in upper {
            guard CodeNormalizer.isAsciiAlnum(ch) else { continue }
            switch ch {
            case "O": out.append("0")
            case "I", "L": out.append("1")
            default: out.append(ch)
            }
        }
        return out
    }

    /// normalize 済みの値が生成されうる形か。
    public static func isWellFormed(_ normalized: String) -> Bool {
        normalized.count == length && normalized.allSatisfy { alphabetSet.contains($0) }
    }
}
