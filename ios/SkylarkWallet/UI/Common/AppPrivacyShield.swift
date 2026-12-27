import UIKit

/// アプリ履歴（App Switcher）スナップショットに内容が映らないよう、
/// willResignActive のタイミングで全ウィンドウの最前面へ同期的にブラーシールドを表示する。
@MainActor
public final class AppPrivacyShield {
    public static let shared = AppPrivacyShield()

    private let shieldTag = 948_271
    private var installed = false
    private var observers: [NSObjectProtocol] = []

    private init() {}

    public func install() {
        guard !installed else { return }
        installed = true

        let center = NotificationCenter.default
        let resignObserver = center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showShields()
            }
        }
        let activeObserver = center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hideShields()
            }
        }
        observers = [resignObserver, activeObserver]
    }

    private func showShields() {
        for window in targetWindows() {
            if let existing = window.viewWithTag(shieldTag) {
                existing.layer.removeAllAnimations()
                existing.alpha = 1.0
                window.bringSubviewToFront(existing)
                continue
            }
            let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
            blurView.tag = shieldTag
            blurView.frame = window.bounds
            blurView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            blurView.alpha = 1.0

            let icon = UIImageView(image: UIImage(systemName: "lock.shield.fill"))
            icon.tintColor = UIColor.secondaryLabel
            icon.contentMode = .scaleAspectFit
            icon.translatesAutoresizingMaskIntoConstraints = false
            blurView.contentView.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: blurView.contentView.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: blurView.contentView.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 48),
                icon.heightAnchor.constraint(equalToConstant: 48),
            ])

            window.addSubview(blurView)
            window.bringSubviewToFront(blurView)
            // スナップショット撮影前に確実に描画を反映する
            blurView.layoutIfNeeded()
        }
    }

    private func hideShields() {
        for window in targetWindows() {
            guard let shield = window.viewWithTag(shieldTag) else { continue }
            shield.layer.removeAllAnimations()
            UIView.animate(
                withDuration: 0.18,
                animations: { shield.alpha = 0.0 },
                completion: { finished in
                    if finished {
                        shield.removeFromSuperview()
                    }
                }
            )
        }
    }

    private func targetWindows() -> [UIWindow] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { $0.windowLevel >= .normal && $0.windowLevel < .statusBar && !$0.isHidden }
    }
}
