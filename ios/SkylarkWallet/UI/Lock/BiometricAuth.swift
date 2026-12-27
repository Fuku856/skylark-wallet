import Foundation
import LocalAuthentication

/// Face ID / Touch ID / パスコードによる本人確認ヘルパー。
public enum BiometricAuth {
    public enum AuthError: Error, Equatable {
        case unavailable(String)
        case cancelled
        case failed(String)
    }

    public static func canAuthenticate() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    public static func authenticate(reason: String) async -> Result<Void, AuthError> {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return .failure(.unavailable("本人確認を行うには、端末の設定で Face ID・Touch ID またはパスコードを設定してください。"))
        }

        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return success ? .success(()) : .failure(.failed("認証に失敗しました。"))
        } catch let laError as LAError {
            switch laError.code {
            case .userCancel, .systemCancel, .appCancel:
                return .failure(.cancelled)
            case .passcodeNotSet, .biometryNotAvailable, .biometryNotEnrolled:
                return .failure(.unavailable("本人確認を行うには、端末の設定で Face ID・Touch ID またはパスコードを設定してください。"))
            default:
                return .failure(.failed(laError.localizedDescription))
            }
        } catch {
            return .failure(.failed(error.localizedDescription))
        }
    }
}
