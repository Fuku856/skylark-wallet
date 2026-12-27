import Foundation
import Observation

@Observable
public final class SettingsRepository {
    private enum Keys {
        static let termsAgreed = "terms_agreed"
        static let termsPrompted = "terms_prompted"
        static let biometricLock = "biometric_lock"
        static let autoBrightness = "auto_brightness"
        static let expiryNotification = "expiry_notification"
        static let notifiedKeys = "notified_keys"
        static let themeMode = "theme_mode"
        static let barcodeOrder = "barcode_order"
        static let debugLog = "debug_log"
        static let disableScreenshotProtection = "disable_screenshot_protection"
    }

    private let defaults: UserDefaults
    public private(set) var settings: AppSettings

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loaded = Self.load(from: defaults)
        self.settings = loaded
        DebugLog.enabled = loaded.debugLog
    }

    private static func load(from defaults: UserDefaults) -> AppSettings {
        let theme = defaults.string(forKey: Keys.themeMode).flatMap(ThemeMode.init(rawValue:)) ?? .system
        let order = defaults.string(forKey: Keys.barcodeOrder).flatMap(BarcodeOrder.init(rawValue:)) ?? .expiry
        let autoBrightness = defaults.object(forKey: Keys.autoBrightness) as? Bool ?? true
        return AppSettings(
            termsAgreed: defaults.bool(forKey: Keys.termsAgreed),
            termsPrompted: defaults.bool(forKey: Keys.termsPrompted),
            biometricLock: defaults.bool(forKey: Keys.biometricLock),
            autoBrightness: autoBrightness,
            expiryNotification: defaults.bool(forKey: Keys.expiryNotification),
            themeMode: theme,
            barcodeOrder: order,
            debugLog: defaults.bool(forKey: Keys.debugLog),
            disableScreenshotProtection: defaults.bool(forKey: Keys.disableScreenshotProtection)
        )
    }

    public func setTermsAgreed(_ agreed: Bool) {
        defaults.set(agreed, forKey: Keys.termsAgreed)
        defaults.set(true, forKey: Keys.termsPrompted)
        settings.termsAgreed = agreed
        settings.termsPrompted = true
    }

    public func setBiometricLock(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.biometricLock)
        settings.biometricLock = enabled
    }

    public func setAutoBrightness(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.autoBrightness)
        settings.autoBrightness = enabled
    }

    public func setExpiryNotification(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.expiryNotification)
        settings.expiryNotification = enabled
    }

    public func setThemeMode(_ mode: ThemeMode) {
        defaults.set(mode.rawValue, forKey: Keys.themeMode)
        settings.themeMode = mode
    }

    public func setBarcodeOrder(_ order: BarcodeOrder) {
        defaults.set(order.rawValue, forKey: Keys.barcodeOrder)
        settings.barcodeOrder = order
    }

    public func setDebugLog(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.debugLog)
        settings.debugLog = enabled
        DebugLog.enabled = enabled
    }

    public func setDisableScreenshotProtection(_ disabled: Bool) {
        defaults.set(disabled, forKey: Keys.disableScreenshotProtection)
        settings.disableScreenshotProtection = disabled
    }

    public func notifiedKeys() -> Set<String> {
        Set(defaults.stringArray(forKey: Keys.notifiedKeys) ?? [])
    }

    public func setNotifiedKeys(_ keys: Set<String>) {
        defaults.set(Array(keys), forKey: Keys.notifiedKeys)
    }
}
