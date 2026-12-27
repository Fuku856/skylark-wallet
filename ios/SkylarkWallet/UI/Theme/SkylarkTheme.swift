import SwiftUI
import UIKit

/// 視認性・コントラストを重視したライト／ダーク動的カラー定義。
public enum SkylarkColors {
    public static let primary = dynamic(light: 0x1B6B30, dark: 0x7CD982)
    public static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x003311)
    public static let primaryContainer = dynamic(light: 0xDFF5E1, dark: 0x183D22)
    public static let onPrimaryContainer = dynamic(light: 0x0A3616, dark: 0xE3F9E5)

    public static let tertiary = dynamic(light: 0xB34B14, dark: 0xFFB58A)
    public static let tertiaryContainer = dynamic(light: 0xFFE3D3, dark: 0x632807)
    public static let onTertiaryContainer = dynamic(light: 0x4A1800, dark: 0xFFE3D3)

    public static let errorContainer = dynamic(light: 0xFFE0DC, dark: 0x6E1418)
    public static let onErrorContainer = dynamic(light: 0x690005, dark: 0xFFDAD6)

    public static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    public static let pageBackground = Color(uiColor: .systemGroupedBackground)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        })
    }
}

public extension ThemeMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
