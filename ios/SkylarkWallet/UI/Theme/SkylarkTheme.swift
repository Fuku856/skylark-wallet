import SwiftUI
import UIKit

/// Android 版 Theme.kt（グリーン系パレット）に準拠したライト／ダーク動的カラー定義。
public enum SkylarkColors {
    public static let primary = dynamic(light: 0x2E6B30, dark: 0x98D58F)
    public static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x00390F)
    public static let primaryContainer = dynamic(light: 0xB4F1A9, dark: 0x14521B)
    public static let onPrimaryContainer = dynamic(light: 0x00210A, dark: 0xB4F1A9)

    public static let tertiary = dynamic(light: 0xB0501E, dark: 0xFFB693)
    public static let tertiaryContainer = dynamic(light: 0xFFDBCB, dark: 0x8A3A0A)
    public static let onTertiaryContainer = dynamic(light: 0x391000, dark: 0xFFDBCB)

    public static let errorContainer = dynamic(light: 0xFFDAD6, dark: 0x93000A)
    public static let onErrorContainer = dynamic(light: 0x410002, dark: 0xFFDAD6)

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
