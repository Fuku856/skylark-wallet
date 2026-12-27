import Foundation
import os

/// アプリ全体の診断ログ。裏設定が ON のときだけ os.Logger に出力する。
/// ご優待番号・バーコード番号・残高・Cookie 値・reCAPTCHA トークン・メモ・パスワードは絶対に出さない。
public enum DebugLog {
    private static let subsystem = "app.skylark.wallet"
    private static let lock = NSLock()
    private static var _enabled = false

    public static var enabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _enabled
        }
        set {
            lock.lock()
            _enabled = newValue
            lock.unlock()
        }
    }

    public static func log(_ category: String, _ message: String) {
        guard enabled else { return }
        let logger = Logger(subsystem: subsystem, category: category)
        logger.debug("\(message, privacy: .public)")
    }

    public static func error(_ category: String, _ message: String, error: Error) {
        guard enabled else { return }
        let logger = Logger(subsystem: subsystem, category: category)
        logger.error("\(message, privacy: .public): \(causeChain(error), privacy: .public)")
    }

    /// 例外のメッセージには機密が含まれうるため、型名のみを連結して返す。
    public static func causeChain(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(type(of: error))(\(nsError.domain):\(nsError.code))"
    }
}
