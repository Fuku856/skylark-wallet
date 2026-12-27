import Foundation

/// 端末移行用のバックアップファイルを書き出す・読み込む。
public final class BackupManager: @unchecked Sendable {
    public struct ExportResult: Sendable {
        public let password: String
        public let count: Int
        public let data: Data
    }

    public static let fileExtension = "skwb"
    /// 結果 HTML を含めても券1枚あたり数十 KB（圧縮後）なので、十分な余裕がある。
    public static let maxFileSize = 32 * 1024 * 1024

    private let repository: any VoucherRepositoryProtocol

    public init(repository: any VoucherRepositoryProtocol) {
        self.repository = repository
    }

    /// 既定ファイル名（skylark-wallet-backup-YYYYMMDD.skwb）。
    public static func defaultFilename(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo")
        formatter.dateFormat = "yyyyMMdd"
        return "skylark-wallet-backup-\(formatter.string(from: date)).\(fileExtension)"
    }

    /// 券を新しいパスワードで暗号化したデータを生成する。
    public func createExportData() async throws -> ExportResult {
        do {
            let vouchers = await repository.exportBackup()
            let (password, fileData) = try await Task.detached(priority: .userInitiated) {
                let password = BackupPassword.generate()
                let payload = try BackupPayload.encode(vouchers: vouchers)
                let fileData = try BackupFormat.seal(plain: payload, password: BackupPassword.normalize(password))
                return (password, fileData)
            }.value
            DebugLog.log("backup", "export ok")
            return ExportResult(password: password, count: vouchers.count, data: fileData)
        } catch {
            DebugLog.log("backup", "export failed \(DebugLog.causeChain(error))")
            throw error
        }
    }

    /// セキュリティスコープ URL のバックアップをパスワードで復号し、登録済みでない券を追加する。
    public func importBackup(from url: URL, password: String) async throws -> ImportSummary {
        do {
            let entries = try await Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                let fileData = try Self.readFileLimited(url: url, maxSize: Self.maxFileSize)
                let plain = try BackupFormat.open(file: fileData, password: BackupPassword.normalize(password))
                return try BackupPayload.decode(bytes: plain)
            }.value
            let summary = try await repository.importBackup(entries)
            DebugLog.log("backup", "import ok")
            return summary
        } catch {
            DebugLog.log("backup", "import failed \(DebugLog.causeChain(error))")
            throw error
        }
    }

    /// 巨大ファイルによる OOM を防ぐため、上限サイズまでチャンク読み込みする。
    private static func readFileLimited(url: URL, maxSize: Int) throws -> Data {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes?[.size] as? Int, size > maxSize {
            throw BackupError.notBackupFile
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let chunkSize = 64 * 1024
        var result = Data()
        while true {
            guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                break
            }
            if result.count + chunk.count > maxSize {
                throw BackupError.notBackupFile
            }
            result.append(chunk)
        }
        return result
    }
}
