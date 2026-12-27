import CryptoKit
import Foundation
import Security

public enum CipherError: Error {
    case keychainFailure(OSStatus)
    case invalidBase64
    case invalidUtf8
    case encryptionFailed
}

/// Keychain（ThisDeviceOnly / バックアップ除外）に保存した256bitマスターキーと
/// CryptoKit AES-256-GCM で文字列を暗号化する。associatedData には券 ID を渡す。
public final class KeychainAeadCipher: StringCipher, @unchecked Sendable {
    private static let service = "app.skylark.wallet.masterkey"
    private static let account = "v1"

    private let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public static func createDefault() throws -> KeychainAeadCipher {
        let keyData = try loadOrCreateMasterKey()
        return KeychainAeadCipher(key: SymmetricKey(data: keyData))
    }

    public func encrypt(_ plain: String, associatedData: String) throws -> String {
        let sealed = try AES.GCM.seal(
            Data(plain.utf8),
            using: key,
            authenticating: Data(associatedData.utf8)
        )
        guard let combined = sealed.combined else {
            throw CipherError.encryptionFailed
        }
        return combined.base64EncodedString()
    }

    public func decrypt(_ cipherText: String, associatedData: String) throws -> String {
        guard let data = Data(base64Encoded: cipherText) else {
            throw CipherError.invalidBase64
        }
        let box = try AES.GCM.SealedBox(combined: data)
        let plainData = try AES.GCM.open(box, using: key, authenticating: Data(associatedData.utf8))
        guard let result = String(data: plainData, encoding: .utf8) else {
            throw CipherError.invalidUtf8
        }
        return result
    }

    private static func loadOrCreateMasterKey() throws -> Data {
        if let existing = try loadKey() {
            return existing
        }
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { ptr -> OSStatus in
            guard let base = ptr.baseAddress else { return errSecMemoryError }
            return SecRandomCopyBytes(kSecRandomDefault, 32, base)
        }
        guard status == errSecSuccess else {
            throw CipherError.keychainFailure(status)
        }
        try saveKeyOrReturnExisting(&bytes)
        return bytes
    }

    private static func loadKey() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw CipherError.keychainFailure(status)
        }
        return data
    }

    private static func saveKeyOrReturnExisting(_ data: inout Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = try loadKey() {
            data = existing
            return
        }
        guard status == errSecSuccess else {
            throw CipherError.keychainFailure(status)
        }
    }
}
