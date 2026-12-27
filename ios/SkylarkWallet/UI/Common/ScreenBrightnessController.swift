import UIKit

/// バーコード表示中の画面輝度最大化とスリープ抑止を管理する。
/// OFF 時・画面離脱時・アプリ非アクティブ時に必ず元の輝度とアイドルタイマーへ復元する。
@MainActor
public final class ScreenBrightnessController {
    public static let shared = ScreenBrightnessController()

    private var savedBrightness: CGFloat?
    private var isMaximized = false

    private init() {}

    public func setFullBrightness(_ enabled: Bool) {
        guard let screen = activeScreen() else { return }
        if enabled {
            if !isMaximized {
                savedBrightness = screen.brightness
                isMaximized = true
            }
            screen.brightness = 1.0
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            restore()
        }
    }

    public func restore() {
        guard let screen = activeScreen() else {
            isMaximized = false
            savedBrightness = nil
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }
        if isMaximized, let original = savedBrightness {
            screen.brightness = original
        }
        isMaximized = false
        savedBrightness = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func activeScreen() -> UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) {
            return active.screen
        }
        return scenes.first?.screen
    }
}
