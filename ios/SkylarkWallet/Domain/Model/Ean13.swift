import Foundation

/// JAN（EAN-13）コードのチェックディジット検証および自前95モジュールエンコーダ。
public enum Ean13 {
    public static let moduleCount = 95

    public static func isValid(_ code: String) -> Bool {
        guard code.count == 13, code.allSatisfy({ CodeNormalizer.isAsciiDigit($0) }) else {
            return false
        }
        let first12 = String(code.prefix(12))
        guard let last = code.last?.wholeNumberValue else { return false }
        return checkDigit(first12: first12) == last
    }

    /// 先頭12桁からチェックディジットを計算する。
    public static func checkDigit(first12: String) -> Int? {
        guard first12.count == 12, first12.allSatisfy({ CodeNormalizer.isAsciiDigit($0) }) else {
            return nil
        }
        var sum = 0
        for (index, ch) in first12.enumerated() {
            guard let digit = ch.wholeNumberValue else { return nil }
            sum += digit * (index % 2 == 0 ? 1 : 3)
        }
        return (10 - sum % 10) % 10
    }

    // L-code (odd parity)
    private static let lCodes: [String] = [
        "0001101", "0011001", "0010011", "0111101", "0100011",
        "0110001", "0101111", "0111011", "0110111", "0001011",
    ]

    // G-code (even parity = reversed R-code)
    private static let gCodes: [String] = [
        "0100111", "0110011", "0011011", "0100001", "0011101",
        "0111001", "0000101", "0010001", "0001001", "0010111",
    ]

    // R-code (complement of L-code)
    private static let rCodes: [String] = [
        "1110010", "1100110", "1101100", "1000010", "1011100",
        "1001110", "1010000", "1000100", "1001000", "1110100",
    ]

    // 先頭1桁に応じた左側6桁のパリティパターン（L = 0, G = 1）
    private static let parityPatterns: [String] = [
        "000000", // 0
        "001011", // 1
        "001101", // 2
        "001110", // 3
        "010011", // 4
        "011001", // 5
        "011100", // 6
        "010101", // 7
        "010110", // 8
        "011010", // 9
    ]

    /// 13桁の JAN/EAN-13 コードを95モジュール（true=黒バー, false=白スペース）に変換する。
    /// クワイエットゾーンは含まない。不正なコードなら nil。
    public static func encodeModules(_ code: String) -> [Bool]? {
        guard isValid(code) else { return nil }
        let digits = code.compactMap(\.wholeNumberValue)
        guard digits.count == 13 else { return nil }

        var modules: [Bool] = []
        modules.reserveCapacity(moduleCount)

        // スタートガード: 101
        appendBits("101", to: &modules)

        // 左側6桁（digits[1...6]）
        let pattern = Array(parityPatterns[digits[0]])
        for i in 0..<6 {
            let d = digits[i + 1]
            let bits = (pattern[i] == "0") ? lCodes[d] : gCodes[d]
            appendBits(bits, to: &modules)
        }

        // センターガード: 01010
        appendBits("01010", to: &modules)

        // 右側6桁（digits[7...12]）
        for i in 7..<13 {
            appendBits(rCodes[digits[i]], to: &modules)
        }

        // エンドガード: 101
        appendBits("101", to: &modules)

        return modules.count == moduleCount ? modules : nil
    }

    private static func appendBits(_ bits: String, to array: inout [Bool]) {
        for ch in bits {
            array.append(ch == "1")
        }
    }
}
