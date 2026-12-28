import Observation
import SwiftUI
import UIKit

/// スクリーンショット保護の診断情報（実機確認用）。機密データは保持しない。
@MainActor
@Observable
public final class SecureScreenDiagnostics {
    public static let shared = SecureScreenDiagnostics()

    public var lastCanvasClassName: String = "未適用"
    public var isCanvasExtracted: Bool = false
    public var screenshotDetectedCount: Int = 0
}

/// 画面保護モディファイア（Android FLAG_SECURE 相当・案A）。
/// - アプリ切替時（scenePhase != .active）および画面収録・ミラーリング時はブラーで隠蔽
/// - UITextField(isSecureTextEntry = true) の内部セキュアキャンバスを抽出し、子 UIHostingController を載せてスクショ保護
/// - 裏設定 disableScreenshotProtection が true の場合はセキュアキャンバスのみ無効化できる
public struct SecureScreenModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isCaptured: Bool = false
    private let active: Bool
    private let disableScreenshotProtection: Bool
    private let onScreenshot: (() -> Void)?

    public init(
        active: Bool = true,
        disableScreenshotProtection: Bool = false,
        onScreenshot: (() -> Void)? = nil
    ) {
        self.active = active
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onScreenshot = onScreenshot
    }

    public func body(content: Content) -> some View {
        ZStack {
            if active && !disableScreenshotProtection {
                Color.black
                    .ignoresSafeArea()
                SecureHostingViewControllerRepresentable {
                    content
                }
            } else {
                content
            }

            if active && (scenePhase != .active || isCaptured) {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .overlay {
                        if isCaptured {
                            VStack(spacing: 8) {
                                Image(systemName: "eye.slash.fill")
                                    .font(.title2)
                                Text("画面収録・ミラーリング中は表示を保護しています")
                                    .font(.footnote)
                                    .multilineTextAlignment(.center)
                            }
                            .padding()
                        }
                    }
            }
        }
        .onAppear {
            updateCapturedState()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            updateCapturedState()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            guard active else { return }
            SecureScreenDiagnostics.shared.screenshotDetectedCount += 1
            DebugLog.log("security", "screenshot detected")
            onScreenshot?()
        }
    }

    private func updateCapturedState() {
        isCaptured = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { $0.screen.isCaptured }
    }
}

public extension View {
    func secureScreen(
        active: Bool = true,
        disableScreenshotProtection: Bool = false,
        onScreenshot: (() -> Void)? = nil
    ) -> some View {
        modifier(
            SecureScreenModifier(
                active: active,
                disableScreenshotProtection: disableScreenshotProtection,
                onScreenshot: onScreenshot
            )
        )
    }
}

/// UIViewController ベースでセキュアキャンバス内に SwiftUI ビューを正しくホストするラッパー。
private struct SecureHostingViewControllerRepresentable<Content: View>: UIViewControllerRepresentable {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeUIViewController(context: Context) -> SecureHostingViewController<Content> {
        SecureHostingViewController(rootView: content)
    }

    func updateUIViewController(_ uiViewController: SecureHostingViewController<Content>, context: Context) {
        uiViewController.update(rootView: content)
    }
}

private final class SecureHostingViewController<Content: View>: UIViewController {
    private let hostingController: UIHostingController<Content>
    private let secureTextField = UITextField()
    private weak var secureCanvasView: UIView?
    private var didAttachSecureCanvas = false

    init(rootView: Content) {
        self.hostingController = UIHostingController(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(rootView: Content) {
        hostingController.rootView = rootView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        hostingController.view.backgroundColor = .clear
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        attachIfNeeded()
    }

    private func attachIfNeeded() {
        guard !didAttachSecureCanvas else { return }
        didAttachSecureCanvas = true

        // 一時的にビュー階層へ追加・レイアウトし、iOS 18/26 の内部セキュアキャンバスビューを生成させる
        secureTextField.isSecureTextEntry = true
        secureTextField.isUserInteractionEnabled = false
        secureTextField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(secureTextField)
        NSLayoutConstraint.activate([
            secureTextField.topAnchor.constraint(equalTo: view.topAnchor),
            secureTextField.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            secureTextField.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            secureTextField.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        view.layoutIfNeeded()
        secureTextField.layoutIfNeeded()

        let candidate = secureTextField.subviews.first { subview in
            let name = String(describing: type(of: subview))
            return name.contains("CanvasView") || name.contains("TextLayout")
        } ?? secureTextField.subviews.first

        // UITextField 自体は階層から外し、フォーカス・キーボードが絶対に発火しないようにする
        secureTextField.removeFromSuperview()

        let targetContainer: UIView
        if let canvas = candidate {
            canvas.subviews.forEach { $0.removeFromSuperview() }
            canvas.removeFromSuperview()
            canvas.backgroundColor = .clear
            canvas.isUserInteractionEnabled = true
            canvas.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(canvas)
            NSLayoutConstraint.activate([
                canvas.topAnchor.constraint(equalTo: view.topAnchor),
                canvas.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                canvas.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                canvas.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
            secureCanvasView = canvas
            targetContainer = canvas
            let className = String(describing: type(of: canvas))
            SecureScreenDiagnostics.shared.lastCanvasClassName = className
            SecureScreenDiagnostics.shared.isCanvasExtracted = true
            DebugLog.log("security", "secure canvas attached class=\(className)")
        } else {
            // 万一取得できない場合も UI が消えないよう通常表示にフォールバックし、診断フラグを残す
            targetContainer = view
            SecureScreenDiagnostics.shared.lastCanvasClassName = "フォールバック(未取得)"
            SecureScreenDiagnostics.shared.isCanvasExtracted = false
            DebugLog.log("security", "secure canvas unavailable, fallback")
        }

        addChild(hostingController)
        targetContainer.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: targetContainer.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: targetContainer.bottomAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: targetContainer.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: targetContainer.trailingAnchor),
        ])
        hostingController.didMove(toParent: self)
    }
}
