import Foundation

public struct AppSettings: Equatable, Sendable {
    /// サイトの利用規約に同意済みか。同意済みのときだけ照会でき、入力画面の同意欄にチェックを入れる。
    public var termsAgreed: Bool
    /// 初回の規約同意画面を表示済みか。
    public var termsPrompted: Bool
    public var biometricLock: Bool
    public var autoBrightness: Bool
    public var expiryNotification: Bool
    public var themeMode: ThemeMode
    /// ホームのバーコードボタンから開いたときの並び順。
    public var barcodeOrder: BarcodeOrder
    /// 照会の診断ログを os.Logger に出すか（裏設定）。
    public var debugLog: Bool
    /// スクリーンショット保護を無効にするか（裏設定・OS 更新等で不具合が出た場合の回避策）。
    public var disableScreenshotProtection: Bool

    public init(
        termsAgreed: Bool = false,
        termsPrompted: Bool = false,
        biometricLock: Bool = false,
        autoBrightness: Bool = true,
        expiryNotification: Bool = false,
        themeMode: ThemeMode = .system,
        barcodeOrder: BarcodeOrder = .expiry,
        debugLog: Bool = false,
        disableScreenshotProtection: Bool = false
    ) {
        self.termsAgreed = termsAgreed
        self.termsPrompted = termsPrompted
        self.biometricLock = biometricLock
        self.autoBrightness = autoBrightness
        self.expiryNotification = expiryNotification
        self.themeMode = themeMode
        self.barcodeOrder = barcodeOrder
        self.debugLog = debugLog
        self.disableScreenshotProtection = disableScreenshotProtection
    }
}

/// 画面の明暗。system は端末の設定に従う。
public enum ThemeMode: String, CaseIterable, Sendable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"
}

/// バーコードを続けて表示するときの並び順。expiry は期限の近い順、balance は残高の少ない順。
public enum BarcodeOrder: String, CaseIterable, Sendable {
    case expiry = "EXPIRY"
    case balance = "BALANCE"
}
