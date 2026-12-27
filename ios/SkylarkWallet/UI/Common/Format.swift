import Foundation

/// 金額・日時・ご優待番号のフォーマット（Android 版 Format.kt と同一仕様）。
public enum Format {
    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private static let japanLocale = Locale(identifier: "ja_JP")
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = japanLocale
        f.numberStyle = .decimal
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = posixLocale
        f.timeZone = tokyo
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = posixLocale
        f.timeZone = tokyo
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    private static let lock = NSLock()

    public static func yen(_ amount: Int) -> String {
        lock.lock()
        defer { lock.unlock() }
        return numberFormatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
    }

    public static func date(_ epochMillis: Int64) -> String {
        lock.lock()
        defer { lock.unlock() }
        return dateFormatter.string(from: Date(timeIntervalSince1970: Double(epochMillis) / 1000.0))
    }

    public static func dateTime(_ epochMillis: Int64) -> String {
        lock.lock()
        defer { lock.unlock() }
        return dateTimeFormatter.string(from: Date(timeIntervalSince1970: Double(epochMillis) / 1000.0))
    }

    /// ご優待番号をサイトの入力欄と同じ3文字ずつに区切る（例: ABC-123-XYZ）。形式が違う番号はそのまま返す。
    public static func code(_ code: String) -> String {
        guard let parts = CodeNormalizer.split(code) else { return code }
        return parts.joined(separator: "-")
    }
}
