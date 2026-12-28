import Foundation
import Observation

/// バックアップ作成・復元処理の抽象化（単体テスト用）。
public protocol BackupManaging: Sendable {
    func createExportData() async throws -> BackupManager.ExportResult
    func importBackup(from url: URL, password: String) async throws -> ImportSummary
}

extension BackupManager: BackupManaging {}

/// バックアップの作成・復元フローの状態管理（Android 版 BackupViewModel 準拠）。
@MainActor
@Observable
public final class BackupViewModel {
    public struct ExportedPassword: Identifiable, Equatable {
        public let id: UUID
        public let password: String
        public let count: Int

        public init(id: UUID = UUID(), password: String, count: Int) {
            self.id = id
            self.password = password
            self.count = count
        }
    }

    public struct PendingImport: Identifiable, Equatable {
        public let id: UUID
        public let url: URL
        public var wrongPassword: Bool

        public init(id: UUID = UUID(), url: URL, wrongPassword: Bool = false) {
            self.id = id
            self.url = url
            self.wrongPassword = wrongPassword
        }
    }

    public struct AlertMessage: Identifiable, Equatable {
        public let id: UUID
        public let title: String
        public let message: String

        public init(id: UUID = UUID(), title: String, message: String) {
            self.id = id
            self.title = title
            self.message = message
        }
    }

    public private(set) var isWorking = false
    public private(set) var pendingExportData: Data?
    public private(set) var exportFilename: String = BackupManager.defaultFilename()
    public var showingExporter = false
    public var displayedExportedPassword: ExportedPassword?
    public var pendingImport: PendingImport?
    public var alertMessage: AlertMessage?

    private let manager: any BackupManaging
    private let authenticate: @MainActor () async -> Result<Void, BiometricAuth.AuthError>
    private var pendingExportedPassword: ExportedPassword?

    public init(
        manager: any BackupManaging,
        authenticate: @escaping @MainActor () async -> Result<Void, BiometricAuth.AuthError>
    ) {
        self.manager = manager
        self.authenticate = authenticate
    }

    /// 本人確認のうえバックアップデータを生成し、ファイル保存画面を開く。
    public func startExport() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        let authResult = await authenticate()
        switch authResult {
        case .success:
            break
        case .failure(.cancelled):
            return
        case let .failure(.unavailable(message)), let .failure(.failed(message)):
            alertMessage = AlertMessage(title: "バックアップ", message: message)
            return
        }

        do {
            let exported = try await manager.createExportData()
            pendingExportData = exported.data
            exportFilename = BackupManager.defaultFilename()
            pendingExportedPassword = ExportedPassword(password: exported.password, count: exported.count)
            showingExporter = true
        } catch {
            alertMessage = AlertMessage(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
        }
    }

    public func clearExportBuffer() {
        pendingExportData = nil
    }

    public func handleExporterCompletion(_ result: Result<URL, Error>) {
        pendingExportData = nil
        showingExporter = false
        switch result {
        case .success:
            displayedExportedPassword = pendingExportedPassword
            pendingExportedPassword = nil
        case let .failure(error):
            pendingExportedPassword = nil
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
                return
            }
            alertMessage = AlertMessage(
                title: "バックアップ",
                message: "ファイルを書き出せませんでした: \(error.localizedDescription)"
            )
        }
    }

    public func dismissExportedPassword() {
        displayedExportedPassword = nil
    }

    public func selectImportFile(_ url: URL) {
        guard !isWorking else { return }
        pendingImport = PendingImport(url: url, wrongPassword: false)
    }

    public func clearImportError() {
        if pendingImport?.wrongPassword == true {
            pendingImport?.wrongPassword = false
        }
    }

    /// バックアップを復元する。パスワード誤りの場合は入力シートを残して再試行できるようにする。
    public func submitImport(password: String) async {
        guard !isWorking, let current = pendingImport else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            let summary = try await manager.importBackup(from: current.url, password: password)
            pendingImport = nil
            var lines = ["\(summary.added) 枚の優待券を追加しました。"]
            if summary.skippedDuplicate > 0 {
                lines.append("登録済みの \(summary.skippedDuplicate) 枚は飛ばしました。")
            }
            if summary.skippedInvalid > 0 {
                lines.append("ご優待番号が正しくない \(summary.skippedInvalid) 枚は飛ばしました。")
            }
            lines.append("移行が終わったら、バックアップファイルとパスワードのメモは削除・処分してください。")
            alertMessage = AlertMessage(title: "復元しました", message: lines.joined(separator: "\n"))
        } catch let error as BackupError {
            switch error {
            case .wrongPasswordOrCorrupted:
                pendingImport?.wrongPassword = true
            case .notBackupFile:
                pendingImport = nil
                alertMessage = AlertMessage(
                    title: "バックアップ",
                    message: "このアプリのバックアップファイルではありません。"
                )
            case .unsupportedVersion:
                pendingImport = nil
                alertMessage = AlertMessage(
                    title: "バックアップ",
                    message: "新しいバージョンのアプリで作成されたファイルです。アプリを更新してから読み込んでください。"
                )
            default:
                pendingImport = nil
                alertMessage = AlertMessage(
                    title: "バックアップ",
                    message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
                )
            }
        } catch {
            pendingImport = nil
            alertMessage = AlertMessage(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
        }
    }

    public func cancelImport() {
        guard !isWorking else { return }
        pendingImport = nil
    }

    public func dismissAlert() {
        alertMessage = nil
    }
}
