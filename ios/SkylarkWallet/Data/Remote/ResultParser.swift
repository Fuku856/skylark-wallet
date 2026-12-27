import Foundation
import SwiftSoup

/// POST 後に返る HTML を解析する（Android 版 ResultParser.kt と同一仕様）。
public enum ResultParser {
    public enum Outcome: Equatable, Sendable {
        case success(VoucherResult)
        case captchaMismatch(message: String?)
        case invalidCode(message: String?)
        /// サイトがご優待番号の取り扱いを一時停止している。
        case suspended(message: String)
        case maintenance
        case unknown
    }

    // --- 結果画面のセレクタ ---
    public static let selectorBalance = "hgroup.ticket p.val"
    public static let selectorCheckedAt = "hgroup.ticket p.date"
    public static let selectorBarcodeNumber = ".bcode span"
    public static let selectorBarcodeImage = ".bcode img"
    public static let selectorExpiry = ".limit"
    public static let selectorError = "p.err"
    public static let selectorMaintenance = "#gh.mainte"
    public static let selectorInputForm = "form[name=codeform]"

    public static let tokyoTimeZone = TimeZone(identifier: "Asia/Tokyo")!

    private static let digits13Regex = try! NSRegularExpression(pattern: "(?<!\\d)\\d{13}(?!\\d)")
    private static let balanceNearLabelRegex = try! NSRegularExpression(pattern: "残高[^0-9０-９]{0,20}?([0-9][0-9,]*)\\s*円")
    private static let amountRegex = try! NSRegularExpression(pattern: "([0-9][0-9,]*)\\s*円")
    private static let firstDigitsRegex = try! NSRegularExpression(pattern: "\\d+")
    private static let expiryRegex = try! NSRegularExpression(
        pattern: "(\\d{4})\\s*年\\s*(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*日\\s*(\\d{1,2})\\s*時\\s*(\\d{1,2})\\s*分\\s*(?:迄|まで)"
    )
    private static let checkedAtRegex = try! NSRegularExpression(
        pattern: "(\\d{4})\\s*年\\s*(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*日\\s*(午前|午後)?\\s*(\\d{1,2})\\s*[:：]\\s*(\\d{2})\\s*時?\\s*点"
    )

    public static func isMaintenance(doc: Document) -> Bool {
        if (try? doc.select(selectorMaintenance).first()) != nil {
            return true
        }
        let title = (try? doc.title()) ?? ""
        if title.range(of: "Maintenance", options: .caseInsensitive) != nil || title.contains("メンテナンス") {
            return true
        }
        let text = normalizedText(doc)
        if text.range(of: "Site Maintenance", options: .caseInsensitive) != nil || text.contains("メンテナンス中") {
            return true
        }
        return false
    }

    public static func parse(_ html: String) -> Outcome {
        guard let doc = try? SwiftSoup.parse(html) else {
            return .unknown
        }
        if isMaintenance(doc: doc) {
            return .maintenance
        }

        let text = normalizedText(doc)
        if let barcode = findBarcode(doc: doc, text: text) {
            guard let balance = findBalance(doc: doc, text: text) else {
                return .unknown
            }
            return .success(
                VoucherResult(
                    balance: balance,
                    barcode13: barcode,
                    expiryAt: findExpiry(doc: doc, text: text),
                    balanceCheckedAt: findCheckedAt(doc: doc, text: text)
                )
            )
        }

        // 入力フォームが再表示された場合はエラー
        if isInputForm(doc: doc) {
            let elements = (try? doc.select(selectorError).array()) ?? []
            let messages = elements
                .compactMap { try? $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let suspended = messages.filter { isSuspension($0) }
            if !suspended.isEmpty {
                return .suspended(message: suspended.joined(separator: "\n"))
            }
            let codeErrors = messages.filter { isCodeError($0) }
            if !codeErrors.isEmpty {
                return .invalidCode(message: codeErrors.joined(separator: "\n"))
            }
            let joined = messages.joined(separator: "\n")
            return .captchaMismatch(message: joined.isEmpty ? nil : joined)
        }

        if text.contains("メンテナンス中") {
            return .maintenance
        }
        return .unknown
    }

    /// 入力画面（ご優待番号のフォーム）か。
    public static func isInputForm(doc: Document) -> Bool {
        if (try? doc.select(selectorInputForm).first()) != nil { return true }
        if (try? doc.select(".g-recaptcha, input[name=g-recaptcha-response]").first()) != nil { return true }
        if (try? doc.select("input[name=captchakey]").first()) != nil { return true }
        return false
    }

    /// 結果画面の各項目がセレクタで取れたか本文の正規表現で取れたかの診断文字列。値は含めない。
    public static func selectorReport(_ html: String) -> String {
        guard let doc = try? SwiftSoup.parse(html) else { return "parse=error" }
        func hit(_ selector: String) -> String {
            ((try? doc.select(selector).first()) != nil) ? "selector" : "text"
        }
        let imageHit = ((try? doc.select(selectorBarcodeImage).first()) != nil) ? "selector" : "none"
        return [
            "balance=\(hit(selectorBalance))",
            "barcode=\(hit(selectorBarcodeNumber))",
            "barcodeImage=\(imageHit)",
            "expiry=\(hit(selectorExpiry))",
            "checkedAt=\(hit(selectorCheckedAt))",
        ].joined(separator: " ")
    }

    public static func barcodeImageSources(doc: Document) -> [String] {
        let images = (try? doc.select(selectorBarcodeImage).array()) ?? []
        return images
            .compactMap { try? $0.attr("src") }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func findBarcode(doc: Document, text: String) -> String? {
        if let spans = try? doc.select(selectorBarcodeNumber).array() {
            for el in spans {
                let raw = (try? el.text()) ?? ""
                let digits = toHalfWidth(raw).filter { CodeNormalizer.isAsciiDigit($0) }
                if Ean13.isValid(digits) { return digits }
            }
        }
        if let imgs = try? doc.select(selectorBarcodeImage).array() {
            for el in imgs {
                let raw = (try? el.attr("alt")) ?? ""
                let digits = toHalfWidth(raw).filter { CodeNormalizer.isAsciiDigit($0) }
                if Ean13.isValid(digits) { return digits }
            }
        }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        for match in digits13Regex.matches(in: text, range: range) {
            let candidate = ns.substring(with: match.range)
            if Ean13.isValid(candidate) { return candidate }
        }
        return nil
    }

    private static func findBalance(doc: Document, text: String) -> Int? {
        if let el = try? doc.select(selectorBalance).first(), let raw = try? el.text() {
            let cleaned = toHalfWidth(raw).replacingOccurrences(of: ",", with: "")
            if let match = firstMatch(firstDigitsRegex, in: cleaned) {
                let ns = cleaned as NSString
                if let value = Int(ns.substring(with: match.range)) {
                    return value
                }
            }
        }
        let match = firstMatch(balanceNearLabelRegex, in: text) ?? firstMatch(amountRegex, in: text)
        guard let match else { return nil }
        let ns = text as NSString
        let amountStr = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")
        return Int(amountStr)
    }

    private static func findExpiry(doc: Document, text: String) -> Int64? {
        if let el = try? doc.select(selectorExpiry).first(),
           let raw = try? el.text() {
            let hw = toHalfWidth(raw)
            if firstMatch(expiryRegex, in: hw) != nil {
                return parseExpiry(hw)
            }
        }
        return parseExpiry(text)
    }

    private static func findCheckedAt(doc: Document, text: String) -> Int64? {
        if let el = try? doc.select(selectorCheckedAt).first(),
           let raw = try? el.text() {
            let hw = toHalfWidth(raw)
            if firstMatch(checkedAtRegex, in: hw) != nil {
                return parseCheckedAt(hw)
            }
        }
        return parseCheckedAt(text)
    }

    /// `2027 年 03月 10日 23時59分迄` → その分の終わり（23:59:59.999 JST）の Epoch Millis。
    public static func parseExpiry(_ text: String) -> Int64? {
        let hw = toHalfWidth(text)
        guard let match = firstMatch(expiryRegex, in: hw) else { return nil }
        let ns = hw as NSString
        guard
            let y = Int(ns.substring(with: match.range(at: 1))),
            let mo = Int(ns.substring(with: match.range(at: 2))),
            let d = Int(ns.substring(with: match.range(at: 3))),
            let h = Int(ns.substring(with: match.range(at: 4))),
            let mi = Int(ns.substring(with: match.range(at: 5)))
        else { return nil }
        return jstMillis(year: y, month: mo, day: d, hour: h, minute: mi, second: 59, millisecond: 999)
    }

    /// `2026年 10月 19日 午後2:29時点の残高` → Epoch Millis（JST）。
    public static func parseCheckedAt(_ text: String) -> Int64? {
        let hw = toHalfWidth(text)
        guard let match = firstMatch(checkedAtRegex, in: hw) else { return nil }
        let ns = hw as NSString
        guard
            let y = Int(ns.substring(with: match.range(at: 1))),
            let mo = Int(ns.substring(with: match.range(at: 2))),
            let d = Int(ns.substring(with: match.range(at: 3))),
            let rawHour = Int(ns.substring(with: match.range(at: 5))),
            let mi = Int(ns.substring(with: match.range(at: 6)))
        else { return nil }

        let ampmRange = match.range(at: 4)
        let ampm = ampmRange.location != NSNotFound ? ns.substring(with: ampmRange) : ""
        var hour = rawHour
        if ampm == "午後", hour < 12 {
            hour += 12
        } else if ampm == "午前", hour == 12 {
            hour = 0
        }
        return jstMillis(year: y, month: mo, day: d, hour: hour, minute: mi, second: 0, millisecond: 0)
    }

    private static func jstMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int,
        millisecond: Int
    ) -> Int64? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyoTimeZone
        guard let date = calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        ) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard check.year == year, check.month == month, check.day == day,
              check.hour == hour, check.minute == minute, check.second == second
        else { return nil }
        let secs = Int64(date.timeIntervalSince1970.rounded(.towardZero))
        return secs * 1000 + Int64(millisecond)
    }

    private static func firstMatch(_ regex: NSRegularExpression, in text: String) -> NSTextCheckingResult? {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, range: range)
    }

    private static func isSuspension(_ text: String) -> Bool {
        text.contains("一時停止")
    }

    private static func isCodeError(_ text: String) -> Bool {
        text.contains("優待") && !text.contains("画像") && !text.contains("認証")
    }

    private static func normalizedText(_ doc: Document) -> String {
        let bodyText = (try? doc.body()?.text()) ?? ""
        return toHalfWidth(bodyText)
    }

    /// 全角数字・コロン・カンマ・空白を半角にする。
    public static func toHalfWidth(_ input: String) -> String {
        var out = ""
        out.reserveCapacity(input.count)
        for ch in input {
            guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else {
                out.append(ch)
                continue
            }
            switch scalar.value {
            case 0xFF10...0xFF19:
                if let half = UnicodeScalar(0x30 + (scalar.value - 0xFF10)) {
                    out.append(Character(half))
                }
            case 0xFF1A: out.append(":")
            case 0xFF0C: out.append(",")
            case 0x00A0, 0x3000: out.append(" ")
            default: out.append(ch)
            }
        }
        return out
    }
}
