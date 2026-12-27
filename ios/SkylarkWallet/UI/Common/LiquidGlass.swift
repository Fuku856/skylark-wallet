import SwiftUI

/// iOS 26 標準 Liquid Glass のコンテナラッパー（iOS 18〜25 では通常レイアウトにフォールバック）。
public struct SkylarkGlassContainer<Content: View>: View {
    private let spacing: CGFloat
    private let content: () -> Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

public extension View {
    /// 標準 Liquid Glass のカプセル背景（iOS 26+）またはマテリアルカプセル（iOS 18〜25）。
    @ViewBuilder
    func skylarkGlassCapsule(tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(
                    interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
                    in: .capsule
                )
            } else {
                self.glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: .capsule
                )
            }
        } else {
            if let tint {
                self.background(tint, in: Capsule())
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            } else {
                self.background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
            }
        }
    }

    /// 標準 Liquid Glass の円形背景（iOS 26+）またはマテリアル円形（iOS 18〜25）。
    @ViewBuilder
    func skylarkGlassCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(
                    interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
                    in: .circle
                )
            } else {
                self.glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: .circle
                )
            }
        } else {
            if let tint {
                self.background(tint, in: Circle())
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            } else {
                self.background(.regularMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
            }
        }
    }

    /// 標準 Liquid Glass ボタンスタイル（iOS 26+）または bordered（iOS 18〜25）。
    @ViewBuilder
    func skylarkGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }

    /// 標準 Liquid Glass のカプセル型ボタン（iOS 26+）または bordered カプセルボタン（iOS 18〜25）。
    func skylarkGlassCapsuleButton(prominent: Bool = false) -> some View {
        self.skylarkGlassButton(prominent: prominent)
            .buttonBorderShape(.capsule)
    }

    /// 標準 Liquid Glass の円形ボタン（iOS 26+）または bordered 円形ボタン（iOS 18〜25）。
    func skylarkGlassCircleButton(prominent: Bool = false) -> some View {
        self.skylarkGlassButton(prominent: prominent)
            .buttonBorderShape(.circle)
    }
}

public extension ToolbarContent {
    /// iOS 26 の自動 Liquid Glass ツールバー背景を非表示にする（iOS 18〜25 ではそのまま）。
    @ToolbarContentBuilder
    func skylarkHideGlassBackground() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
