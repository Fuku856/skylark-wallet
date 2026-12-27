import SwiftUI
import UIKit

/// 画面保護モディファイア（Android FLAG_SECURE 相当・案A）。
/// - アプリ切替時（scenePhase != .active）はブラーで内容を隠蔽
/// - UITextField(isSecureTextEntry = true) のセキュアレイヤーでスクリーンショット時に黒塗り保護
/// - 裏設定 disableProtection が true の場合はセキュアレイヤーのみ無効化できる
public struct SecureScreenModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    private let active: Bool
    private let disableScreenshotProtection: Bool

    public init(active: Bool = true, disableScreenshotProtection: Bool = false) {
        self.active = active
        self.disableScreenshotProtection = disableScreenshotProtection
    }

    public func body(content: Content) -> some View {
        ZStack {
            if active && !disableScreenshotProtection {
                ScreenshotPreventView {
                    content
                }
            } else {
                content
            }

            if active && scenePhase != .active {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
            }
        }
    }
}

public extension View {
    func secureScreen(active: Bool = true, disableScreenshotProtection: Bool = false) -> some View {
        modifier(SecureScreenModifier(active: active, disableScreenshotProtection: disableScreenshotProtection))
    }
}

/// UITextField のセキュア入力コンテナ上に SwiftUI ビューを配置するラッパー。
private struct ScreenshotPreventView<Content: View>: UIViewRepresentable {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.isSecureTextEntry = true
        field.isUserInteractionEnabled = true
        field.backgroundColor = .clear

        let host = context.coordinator.hostingController
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false

        // iOS 18 の UITextLayoutCanvasView に子ビューを入れることでスクショ保護とタッチ操作を両立する
        if let container = field.subviews.first {
            container.isUserInteractionEnabled = true
            container.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.topAnchor.constraint(equalTo: container.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
        } else {
            field.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.topAnchor.constraint(equalTo: field.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: field.bottomAnchor),
                host.view.leadingAnchor.constraint(equalTo: field.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            ])
        }
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.hostingController.rootView = content
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(hostingController: UIHostingController(rootView: content))
    }

    final class Coordinator {
        let hostingController: UIHostingController<Content>

        init(hostingController: UIHostingController<Content>) {
            self.hostingController = hostingController
        }
    }
}
