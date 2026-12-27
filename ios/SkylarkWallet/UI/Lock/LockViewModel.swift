import Foundation
import Observation

/// 生体認証ロックの状態管理（Android 版 LockViewModel.kt 準拠）。
@MainActor
@Observable
public final class LockViewModel {
    public var unlocked: Bool = false
    public var authenticating: Bool = false
    public var canAuthenticate: Bool

    public init() {
        self.canAuthenticate = BiometricAuth.canAuthenticate()
    }

    public func refreshCapability() {
        canAuthenticate = BiometricAuth.canAuthenticate()
    }

    public func lock() {
        unlocked = false
    }

    public func unlockIfDisabled(biometricLock: Bool) {
        if !biometricLock {
            unlocked = true
        }
    }

    public func authenticateForUnlock() {
        guard !authenticating else { return }
        authenticating = true
        Task { [weak self] in
            guard let self else { return }
            let result = await BiometricAuth.authenticate(reason: "優待券を表示するには認証してください")
            self.authenticating = false
            switch result {
            case .success:
                self.unlocked = true
            case .failure(.unavailable):
                // 認証手段が端末から消えた場合は閉じ込めを防ぐためロック解除する
                self.canAuthenticate = false
            case .failure(.cancelled), .failure(.failed):
                break
            }
        }
    }
}
