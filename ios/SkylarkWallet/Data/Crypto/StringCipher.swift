import Foundation

/// 文字列を associatedData 付き AEAD で暗号化・復号するインタフェース。
public protocol StringCipher: Sendable {
    func encrypt(_ plain: String, associatedData: String) throws -> String
    func decrypt(_ cipherText: String, associatedData: String) throws -> String
}
