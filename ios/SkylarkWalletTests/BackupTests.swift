@testable import SkylarkWallet
import XCTest

final class BackupPasswordTests: XCTestCase {
    func testGeneratesFiveGroupsOfFour() {
        let password = BackupPassword.generate()
        let regex = try! NSRegularExpression(pattern: "^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){4}$")
        let range = NSRange(password.startIndex..., in: password)
        XCTAssertNotNil(regex.firstMatch(in: password, range: range), password)
        XCTAssertTrue(BackupPassword.isWellFormed(BackupPassword.normalize(password)))
    }

    func testGeneratesDifferentPasswords() {
        XCTAssertNotEqual(BackupPassword.generate(), BackupPassword.generate())
    }

    func testNormalizesGeneratedPassword() {
        XCTAssertEqual(BackupPassword.normalize("ABCD-0123-EFGH-4567-JKMN"), "ABCD0123EFGH4567JKMN")
    }

    func testAcceptsLowercaseFullwidthAndSpaces() {
        XCTAssertEqual(BackupPassword.normalize("abcd 0123 ｅｆｇｈ－４５６７ jkmn"), "ABCD0123EFGH4567JKMN")
    }

    func testReadsAmbiguousLettersAsDigits() {
        XCTAssertEqual(BackupPassword.normalize("OIlL"), "0111")
    }

    func testRejectsWrongLengthAndInvalidAlphabet() {
        XCTAssertFalse(BackupPassword.isWellFormed(BackupPassword.normalize("ABCD-0123-EFGH-4567")))
        XCTAssertFalse(BackupPassword.isWellFormed("ABCD0123EFGH4567JKMU"))
    }
}

final class BackupPayloadTests: XCTestCase {
    private let full = VoucherBackup(
        code9: "ABC123XYZ",
        barcode13: "6674577439187",
        resultHtml: "<p>残高</p>",
        balance: 1500,
        expiryAt: 1_800_000_000_000,
        balanceCheckedAt: 1_700_000_000_000,
        lastUpdatedAt: 1_700_000_000_001,
        memo: "家族の分",
        createdAt: 1_690_000_000_000
    )
    private let minimal = VoucherBackup(
        code9: "000000001",
        barcode13: nil,
        resultHtml: nil,
        balance: nil,
        expiryAt: nil,
        balanceCheckedAt: nil,
        lastUpdatedAt: nil,
        memo: "",
        createdAt: 1
    )

    func testRoundTrips() throws {
        let encoded = try BackupPayload.encode(vouchers: [full, minimal])
        let decoded = try BackupPayload.decode(bytes: encoded)
        XCTAssertEqual(decoded, [full, minimal])
    }

    func testIgnoresUnknownKeys() throws {
        let json = #"{"version":1,"exportedAt":0,"extra":true,"vouchers":[{"code9":"000000001","createdAt":1,"future":"x"}]}"#
        let gz = try BackupPayload.gzip(Data(json.utf8))
        XCTAssertEqual(try BackupPayload.decode(bytes: gz), [minimal])
    }

    func testRejectsNewerPayloadVersion() throws {
        let gz = try BackupPayload.gzip(Data(#"{"version":2,"exportedAt":0,"vouchers":[]}"#.utf8))
        XCTAssertThrowsError(try BackupPayload.decode(bytes: gz)) { error in
            XCTAssertEqual(error as? BackupError, .unsupportedVersion)
        }
    }

    func testRejectsBrokenJsonAndNonGzipAndOversized() throws {
        let broken = try BackupPayload.gzip(Data(#"{"version":1,"#.utf8))
        XCTAssertThrowsError(try BackupPayload.decode(bytes: broken)) { error in
            XCTAssertEqual(error as? BackupError, .wrongPasswordOrCorrupted)
        }
        XCTAssertThrowsError(try BackupPayload.decode(bytes: Data("plain text".utf8))) { error in
            XCTAssertEqual(error as? BackupError, .wrongPasswordOrCorrupted)
        }
        let big = try BackupPayload.gzip(Data(String(repeating: " ", count: 10_000).utf8))
        XCTAssertThrowsError(try BackupPayload.decode(bytes: big, maxPlainSize: 1_000)) { error in
            XCTAssertEqual(error as? BackupError, .wrongPasswordOrCorrupted)
        }
    }
}

final class BackupFormatTests: XCTestCase {
    private let plain = Data("ABC123XYZ 6674577439187 残高".utf8)
    private let password = "ABCD0123EFGH4567JKMN"

    /// Java Cipher("AES/GCM/NoPadding") + GZIPOutputStream で生成した Android 互換固定ベクター。
    private let androidVectorBase64 =
        "U0tXQgEBAAGGoAABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhvCojv5wwe/pjyLG7stodcpzcV+MD6Wcfaelcm3lC8juLiYwWg/G74rFcZIeaHmhf+SniNUZD7wxH6jsN7WWfbTQfy94SLC2A0P3Izkn6/wQkbeWarr4/C11sqr95IOGvEaGi0IXdOB5hL0o0H0RPa2k2mPxB7UbAIADYUk+f+mjmhpkPBEYp+dwM6sGb/FhEOQ4hIZCpIsvVkq+GP/28IZCHXzHScQ3ewIwdqWLbE9BEYglhKlXaosz0Vc4tAdMnHaewLWSaAw4Xg0UA3q9i1QzCPB3CE+goleEuZSNxiGeCrNtlreCnLXfCc/pbInY0gxPg1IacVllj1jgpt6fsGAji0GzkJQlNUn"

    private func seal(_ data: Data? = nil) throws -> Data {
        try BackupFormat.seal(plain: data ?? plain, password: password, iterations: BackupFormat.minIterations)
    }

    func testDecryptsAndroidCompatibleFixedVector() throws {
        guard let fileData = Data(base64Encoded: androidVectorBase64) else {
            return XCTFail("Invalid base64 vector")
        }
        let plainPayload = try BackupFormat.open(file: fileData, password: password)
        let vouchers = try BackupPayload.decode(bytes: plainPayload)
        XCTAssertEqual(vouchers.count, 2)
        XCTAssertEqual(vouchers[0].code9, "ABC123XYZ")
        XCTAssertEqual(vouchers[0].barcode13, "6674577439187")
        XCTAssertEqual(vouchers[0].resultHtml, "<p>残高</p>")
        XCTAssertEqual(vouchers[0].balance, 1500)
        XCTAssertEqual(vouchers[0].expiryAt, 1_800_000_000_000)
        XCTAssertEqual(vouchers[0].balanceCheckedAt, 1_700_000_000_000)
        XCTAssertEqual(vouchers[0].lastUpdatedAt, 1_700_000_000_001)
        XCTAssertEqual(vouchers[0].memo, "家族の分")
        XCTAssertEqual(vouchers[0].createdAt, 1_690_000_000_000)
        XCTAssertEqual(vouchers[1].code9, "000000001")
        XCTAssertNil(vouchers[1].barcode13)
        XCTAssertNil(vouchers[1].balance)
        XCTAssertEqual(vouchers[1].memo, "")
        XCTAssertEqual(vouchers[1].createdAt, 1)
    }

    func testRoundTripsAndHidesPlaintext() throws {
        let sealed = try seal()
        XCTAssertEqual(try BackupFormat.open(file: sealed, password: password), plain)
        let latin = String(data: sealed, encoding: .isoLatin1) ?? ""
        XCTAssertFalse(latin.contains("ABC123XYZ"))
        XCTAssertFalse(latin.contains("6674577439187"))
    }

    func testSameInputGivesDifferentOutput() throws {
        XCTAssertNotEqual(try seal(), try seal())
    }

    func testRoundTripsEmptyPayload() throws {
        XCTAssertEqual(try BackupFormat.open(file: seal(Data()), password: password), Data())
    }

    func testDetectsWrongPasswordAndTampering() throws {
        let sealed = try seal()
        XCTAssertThrowsError(try BackupFormat.open(file: sealed, password: "ABCD0123EFGH4567JKMP")) {
            XCTAssertEqual($0 as? BackupError, .wrongPasswordOrCorrupted)
        }

        var tamperedSalt = [UInt8](sealed)
        tamperedSalt[12] ^= 1
        XCTAssertThrowsError(try BackupFormat.open(file: Data(tamperedSalt), password: password)) {
            XCTAssertEqual($0 as? BackupError, .wrongPasswordOrCorrupted)
        }

        var tamperedBody = [UInt8](sealed)
        tamperedBody[tamperedBody.count - 20] ^= 1
        XCTAssertThrowsError(try BackupFormat.open(file: Data(tamperedBody), password: password)) {
            XCTAssertEqual($0 as? BackupError, .wrongPasswordOrCorrupted)
        }

        XCTAssertThrowsError(try BackupFormat.open(file: sealed.dropLast(1), password: password)) {
            XCTAssertEqual($0 as? BackupError, .wrongPasswordOrCorrupted)
        }
    }

    func testRejectsInvalidHeaderAndIterations() throws {
        XCTAssertThrowsError(try BackupFormat.open(file: Data("PK\u{03}\u{04} not a backup".utf8), password: password)) {
            XCTAssertEqual($0 as? BackupError, .notBackupFile)
        }
        XCTAssertThrowsError(try BackupFormat.open(file: Data("SKWB".utf8), password: password)) {
            XCTAssertEqual($0 as? BackupError, .notBackupFile)
        }

        var newerVersion = [UInt8](try seal())
        newerVersion[4] = 2
        XCTAssertThrowsError(try BackupFormat.open(file: Data(newerVersion), password: password)) {
            XCTAssertEqual($0 as? BackupError, .unsupportedVersion)
        }

        var excessive = [UInt8](try seal())
        let badIter = Int32(BackupFormat.maxIterations + 1).bigEndian
        withUnsafeBytes(of: badIter) { ptr in
            for i in 0..<4 { excessive[6 + i] = ptr[i] }
        }
        XCTAssertThrowsError(try BackupFormat.open(file: Data(excessive), password: password)) {
            XCTAssertEqual($0 as? BackupError, .notBackupFile)
        }

        // 0xFFFFFFFF のような負の Int32 ビットパターンでもクラッシュせず拒否する
        var negative = [UInt8](try seal())
        for i in 0..<4 { negative[6 + i] = 0xFF }
        XCTAssertThrowsError(try BackupFormat.open(file: Data(negative), password: password)) {
            XCTAssertEqual($0 as? BackupError, .notBackupFile)
        }

        XCTAssertThrowsError(
            try BackupFormat.seal(plain: plain, password: password, iterations: BackupFormat.minIterations - 1)
        ) {
            XCTAssertEqual($0 as? BackupError, .invalidParameter)
        }
    }
}
