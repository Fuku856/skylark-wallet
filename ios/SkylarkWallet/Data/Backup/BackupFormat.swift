import CryptoKit
import Foundation
import Security

/// バックアップファイルを読めなかった理由。
public enum BackupError: Error, Equatable {
    /// このアプリのバックアップファイルではない。
    case notBackupFile
    /// 新しいバージョンのアプリで作られたなど、読めない形式。
    case unsupportedVersion
    /// パスワードが違う、またはファイルが壊れている（AES-GCM では区別できない）。
    case wrongPasswordOrCorrupted
    /// 反復回数などの引数が範囲外。
    case invalidParameter
    /// ファイル I/O 失敗。
    case ioFailure
}

/// バックアップファイルの暗号化コンテナ（形式 v1 / Android 版 BackupFormat.kt とバイナリ完全互換）。
///
/// ```
/// 0   "SKWB"                               4
/// 4   形式のバージョン（1）                 1
/// 5   鍵導出の方式（1 = PBKDF2-HMAC-SHA256） 1
/// 6   反復回数（int32 BE）                  4
/// 10  salt                                 16
/// 26  nonce                                12
/// 38  AES-256-GCM の暗号文と tag (16B)
/// ```
/// 先頭38バイト（ヘッダー）を associated data にして、ヘッダーの改ざんも検知する。
public enum BackupFormat {
    public static let defaultIterations: Int = 200_000
    public static let minIterations: Int = 100_000
    public static let maxIterations: Int = 5_000_000

    private static let magic: [UInt8] = Array("SKWB".utf8)
    private static let version: UInt8 = 1
    private static let kdfPbkdf2Sha256: UInt8 = 1
    private static let saltSize = 16
    private static let nonceSize = 12
    private static let tagSize = 16
    private static let keySize = 32
    private static let headerSize = 4 + 1 + 1 + 4 + saltSize + nonceSize // 38

    public static func seal(
        plain: Data,
        password: String,
        iterations: Int = defaultIterations,
        salt: Data? = nil,
        nonce: Data? = nil
    ) throws -> Data {
        guard (minIterations...maxIterations).contains(iterations) else {
            throw BackupError.invalidParameter
        }
        let saltBytes = try salt ?? randomData(count: saltSize)
        let nonceBytes = try nonce ?? randomData(count: nonceSize)
        guard saltBytes.count == saltSize, nonceBytes.count == nonceSize else {
            throw BackupError.invalidParameter
        }

        var header = Data(capacity: headerSize)
        header.append(contentsOf: magic)
        header.append(version)
        header.append(kdfPbkdf2Sha256)
        var iterBE = Int32(iterations).bigEndian
        withUnsafeBytes(of: &iterBE) { header.append(contentsOf: $0) }
        header.append(saltBytes)
        header.append(nonceBytes)

        let key = try deriveKey(password: password, salt: saltBytes, iterations: iterations)
        let gcmNonce = try AES.GCM.Nonce(data: nonceBytes)
        // Android の Cipher("AES/GCM/NoPadding") と一致させるため ciphertext + tag のみを連結する（combined は使わない）
        let sealed = try AES.GCM.seal(plain, using: key, nonce: gcmNonce, authenticating: header)
        var result = Data(capacity: headerSize + sealed.ciphertext.count + sealed.tag.count)
        result.append(header)
        result.append(sealed.ciphertext)
        result.append(sealed.tag)
        return result
    }

    public static func open(file: Data, password: String) throws -> Data {
        guard file.count >= headerSize else {
            throw BackupError.notBackupFile
        }
        let fileMagic = Array(file.prefix(magic.count))
        guard fileMagic == magic else {
            throw BackupError.notBackupFile
        }
        let bytes = [UInt8](file)
        guard bytes[4] == version, bytes[5] == kdfPbkdf2Sha256 else {
            throw BackupError.unsupportedVersion
        }
        let rawIter: UInt32 = bytes[6..<10].reduce(0) { ($0 << 8) | UInt32($1) }
        let iterations = Int(Int32(bitPattern: rawIter))
        guard (minIterations...maxIterations).contains(iterations) else {
            throw BackupError.notBackupFile
        }
        let salt = Data(bytes[10..<(10 + saltSize)])
        let nonce = Data(bytes[(10 + saltSize)..<headerSize])
        let header = Data(bytes[0..<headerSize])

        let bodyCount = file.count - headerSize
        guard bodyCount >= tagSize else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        let body = file.suffix(bodyCount)
        let ciphertext = Data(body.dropLast(tagSize))
        let tag = Data(body.suffix(tagSize))

        do {
            let key = try deriveKey(password: password, salt: salt, iterations: iterations)
            let gcmNonce = try AES.GCM.Nonce(data: nonce)
            let box = try AES.GCM.SealedBox(nonce: gcmNonce, ciphertext: ciphertext, tag: tag)
            return try AES.GCM.open(box, using: key, authenticating: header)
        } catch {
            throw BackupError.wrongPasswordOrCorrupted
        }
    }

    private static func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        var passwordBytes = [UInt8](password.utf8)
        var derived = [UInt8](repeating: 0, count: keySize)
        defer {
            secureZero(&derived)
            secureZero(&passwordBytes)
        }
        let status = passwordBytes.withUnsafeBufferPointer { pwdPtr -> Int32 in
            salt.withUnsafeBytes { saltPtr -> Int32 in
                let pwdBase = pwdPtr.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: Int8.self) }
                let saltBase = saltPtr.bindMemory(to: UInt8.self).baseAddress
                return CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pwdBase,
                    passwordBytes.count,
                    saltBase,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derived,
                    keySize
                )
            }
        }
        guard status == kCCSuccess else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        return SymmetricKey(data: derived)
    }

    private static func secureZero(_ buffer: inout [UInt8]) {
        guard !buffer.isEmpty else { return }
        let count = buffer.count
        buffer.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                _ = memset_s(base, count, 0, count)
            }
        }
    }

    private static func randomData(count: Int) throws -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { ptr -> OSStatus in
            guard let base = ptr.baseAddress else { return errSecMemoryError }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else {
            throw BackupError.ioFailure
        }
        return bytes
    }
}
