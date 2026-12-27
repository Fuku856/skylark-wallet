import Foundation

/// 暗号化する前の中身（gzip した JSON / Android 版 BackupPayload.kt と完全互換）。
public enum BackupPayload {
    private static let version = 1

    /// 展開後の上限。細工したファイル（圧縮爆弾）でメモリを使い切らないようにする。
    public static let maxPlainSize = 64 * 1024 * 1024

    private struct Root: Codable {
        let version: Int
        let exportedAt: Int64
        let vouchers: [Entry]
    }

    private struct Entry: Codable {
        let code9: String
        let barcode13: String?
        let resultHtml: String?
        let balance: Int?
        let expiryAt: Int64?
        let balanceCheckedAt: Int64?
        let lastUpdatedAt: Int64?
        let memo: String?
        let createdAt: Int64
    }

    public static func encode(
        vouchers: [VoucherBackup],
        exportedAt: Int64 = Voucher.currentTimeMillis()
    ) throws -> Data {
        let entries = vouchers.map {
            Entry(
                code9: $0.code9,
                barcode13: $0.barcode13,
                resultHtml: $0.resultHtml,
                balance: $0.balance,
                expiryAt: $0.expiryAt,
                balanceCheckedAt: $0.balanceCheckedAt,
                lastUpdatedAt: $0.lastUpdatedAt,
                memo: $0.memo,
                createdAt: $0.createdAt
            )
        }
        let root = Root(version: version, exportedAt: exportedAt, vouchers: entries)
        let jsonData = try JSONEncoder().encode(root)
        return try gzip(jsonData)
    }

    public static func decode(bytes: Data, maxPlainSize: Int = maxPlainSize) throws -> [VoucherBackup] {
        let plain = try gunzip(bytes, maxSize: maxPlainSize)
        let root: Root
        do {
            root = try JSONDecoder().decode(Root.self, from: plain)
        } catch {
            throw BackupError.wrongPasswordOrCorrupted
        }
        guard root.version == version else {
            throw BackupError.unsupportedVersion
        }
        return root.vouchers.map {
            VoucherBackup(
                code9: $0.code9,
                barcode13: $0.barcode13,
                resultHtml: $0.resultHtml,
                balance: $0.balance,
                expiryAt: $0.expiryAt,
                balanceCheckedAt: $0.balanceCheckedAt,
                lastUpdatedAt: $0.lastUpdatedAt,
                memo: $0.memo ?? "",
                createdAt: $0.createdAt
            )
        }
    }

    /// libz による GZIP 圧縮（windowBits = MAX_WBITS + 16）。
    public static func gzip(_ data: Data) throws -> Data {
        guard data.count <= Int(UInt32.max) else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            MAX_WBITS + 16,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        defer { deflateEnd(&stream) }

        let chunkSize = 16_384
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let finishStatus: Int32 = data.withUnsafeBytes { inputPtr in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inputPtr.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            repeat {
                buffer.withUnsafeMutableBufferPointer { bufPtr in
                    stream.next_out = bufPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = deflate(&stream, Z_FINISH)
                    let produced = chunkSize - Int(stream.avail_out)
                    if produced > 0, let base = bufPtr.baseAddress {
                        output.append(base, count: produced)
                    }
                }
            } while status == Z_OK
            return status
        }

        guard finishStatus == Z_STREAM_END else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        return output
    }

    /// libz による GZIP 展開（展開サイズ上限付き）。
    public static func gunzip(_ data: Data, maxSize: Int = maxPlainSize) throws -> Data {
        guard !data.isEmpty, data.count <= Int(UInt32.max) else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            MAX_WBITS + 16,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 16_384
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let finalStatus: Int32 = data.withUnsafeBytes { inputPtr in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inputPtr.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            repeat {
                let overflowed = buffer.withUnsafeMutableBufferPointer { bufPtr -> Bool in
                    stream.next_out = bufPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    let produced = chunkSize - Int(stream.avail_out)
                    if produced > 0 {
                        if output.count + produced > maxSize {
                            return true
                        }
                        if let base = bufPtr.baseAddress {
                            output.append(base, count: produced)
                        }
                    } else if status == Z_OK && stream.avail_in == 0 {
                        // 入力が尽きているのに進捗がない不正ストリームでの無限ループを防ぐ
                        return true
                    }
                    return false
                }
                if overflowed { return Z_DATA_ERROR }
            } while status == Z_OK
            return status
        }

        guard finalStatus == Z_STREAM_END else {
            throw BackupError.wrongPasswordOrCorrupted
        }
        return output
    }
}
