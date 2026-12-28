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

    public enum Operation: Equatable {
        case exporting
        case importing
    }

    public private(set) var activeOperation: Operation?
    public var isWorking: Bool { activeOperation != nil }
    public private(set) var pendingExportData: Data?
    public private(set) var exportFilename: String = BackupManager.defaultFilename()
    public var showingExporter = false
    public var displayedExportedPassword: ExportedPassword?
    public var pendingImport: PendingImport?
    public var alertMessage: AlertMessage?

    private let manager: any BackupManaging
    private let authenticate: @MainActor () async -> Result<Void, BiometricAuth.AuthError>
    private let inboxDirectoryProvider: @Sendable () -> URL?
    private let removeFile: @Sendable (URL) -> Void
    private let exporterDismissCleanupDelay: Duration
    private var pendingExportedPassword: ExportedPassword?
    private var deferredAlertMessage: AlertMessage?
    private var exportCompletionHandled = false
    private var exporterCleanupTask: Task<Void, Never>?

    public init(
        manager: any BackupManaging,
        authenticate: @escaping @MainActor () async -> Result<Void, BiometricAuth.AuthError>,
        inboxDirectoryProvider: @escaping @Sendable () -> URL? = {
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("Inbox", isDirectory: true)
        },
        removeFile: @escaping @Sendable (URL) -> Void = { try? FileManager.default.removeItem(at: $0) },
        exporterDismissCleanupDelay: Duration = .seconds(1)
    ) {
        self.manager = manager
        self.authenticate = authenticate
        self.inboxDirectoryProvider = inboxDirectoryProvider
        self.removeFile = removeFile
        self.exporterDismissCleanupDelay = exporterDismissCleanupDelay
    }

    /// 本人確認のうえバックアップデータを生成し、ファイル保存画面を開く。
    public func startExport() async {
        guard !isWorking else { return }
        activeOperation = .exporting
        defer { activeOperation = nil }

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
            exporterCleanupTask?.cancel()
            exporterCleanupTask = nil
            exportCompletionHandled = false
            pendingExportData = exported.data
            exportFilename = BackupManager.defaultFilename()
            pendingExportedPassword = ExportedPassword(password: exported.password, count: exported.count)
            showingExporter = true
        } catch {
            DebugLog.error("backup", "startExport failed", error: error)
            alertMessage = AlertMessage(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
        }
    }

    public func clearExportBuffer() {
        pendingExportData = nil
    }

    /// `fileExporter` の `onCompletion` が未発火のまま閉じられた場合にメモリ上の機密データを破棄する。
    public func onExporterPresentationChanged(_ isPresented: Bool) {
        if isPresented {
            exporterCleanupTask?.cancel()
            exporterCleanupTask = nil
            return
        }
        guard !exportCompletionHandled else { return }
        exporterCleanupTask?.cancel()
        exporterCleanupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: self.exporterDismissCleanupDelay)
            } catch {
                return
            }
            guard !self.exportCompletionHandled else { return }
            self.pendingExportData = nil
            self.pendingExportedPassword = nil
            self.exporterCleanupTask = nil
        }
    }

    public func handleExporterCompletion(_ result: Result<URL, Error>) {
        exportCompletionHandled = true
        exporterCleanupTask?.cancel()
        exporterCleanupTask = nil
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
            DebugLog.error("backup", "exporter failed", error: error)
            alertMessage = AlertMessage(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
        }
    }

    public func handleImporterFailure(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
            return
        }
        DebugLog.error("backup", "importer failed", error: error)
        alertMessage = AlertMessage(
            title: "バックアップ",
            message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
        )
    }

    public func dismissExportedPassword() {
        displayedExportedPassword = nil
    }

    public func selectImportFile(_ url: URL) {
        guard !isWorking, displayedExportedPassword == nil, !showingExporter else {
            cleanupInboxFileIfNeeded(url)
            return
        }
        pendingImport = PendingImport(url: url, wrongPassword: false)
    }

    public func clearImportError() {
        if pendingImport?.wrongPassword == true {
            pendingImport?.wrongPassword = false
        }
    }

    /// バックアップを復元する。パスワード誤りの場合は入力シートを残して再試行できるようにする。
    /// シートを閉じる際の結果アラートは、SwiftUI の遷移競合を避けるため `onImportSheetDismissed()` で表示する。
    public func submitImport(password: String) async {
        guard !isWorking, let current = pendingImport else { return }
        activeOperation = .importing
        defer { activeOperation = nil }

        do {
            let summary = try await manager.importBackup(from: current.url, password: password)
            cleanupInboxFileIfNeeded(current.url)
            var lines = ["\(summary.added) 枚の優待券を追加しました。"]
            if summary.skippedDuplicate > 0 {
                lines.append("登録済みの \(summary.skippedDuplicate) 枚は飛ばしました。")
            }
            if summary.skippedInvalid > 0 {
                lines.append("ご優待番号が正しくない \(summary.skippedInvalid) 枚は飛ばしました。")
            }
            lines.append("移行が終わったら、バックアップファイルとパスワードのメモは削除・処分してください。")
            deferredAlertMessage = AlertMessage(title: "復元しました", message: lines.joined(separator: "\n"))
            pendingImport = nil
        } catch let error as BackupError {
            switch error {
            case .wrongPasswordOrCorrupted:
                pendingImport?.wrongPassword = true
            case .notBackupFile:
                cleanupInboxFileIfNeeded(current.url)
                deferredAlertMessage = AlertMessage(
                    title: "バックアップ",
                    message: "このアプリのバックアップファイルではありません。"
                )
                pendingImport = nil
            case .unsupportedVersion:
                cleanupInboxFileIfNeeded(current.url)
                deferredAlertMessage = AlertMessage(
                    title: "バックアップ",
                    message: "新しいバージョンのアプリで作成されたファイルです。アプリを更新してから読み込んでください。"
                )
                pendingImport = nil
            default:
                cleanupInboxFileIfNeeded(current.url)
                deferredAlertMessage = AlertMessage(
                    title: "バックアップ",
                    message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
                )
                pendingImport = nil
            }
        } catch {
            cleanupInboxFileIfNeeded(current.url)
            deferredAlertMessage = AlertMessage(
                title: "バックアップ",
                message: "ファイルを読み書きできませんでした。保存先を変えてお試しください。"
            )
            pendingImport = nil
        }
    }

    public func onImportSheetDismissed() {
        guard let deferred = deferredAlertMessage else { return }
        deferredAlertMessage = nil
        alertMessage = deferred
    }

    public func cancelImport() {
        guard !isWorking else { return }
        if let current = pendingImport {
            cleanupInboxFileIfNeeded(current.url)
        }
        pendingImport = nil
    }

    public func dismissAlert() {
        alertMessage = nil
    }

    private func cleanupInboxFileIfNeeded(_ url: URL) {
        guard url.isFileURL, let inboxDir = inboxDirectoryProvider() else { return }
        let resolvedFile = url.standardizedFileURL.resolvingSymlinksInPath()
        let resolvedInbox = inboxDir.standardizedFileURL.resolvingSymlinksInPath()
        let inboxPrefix = resolvedInbox.path.hasSuffix("/") ? resolvedInbox.path : resolvedInbox.path + "/"
        guard resolvedFile.path.hasPrefix(inboxPrefix) else { return }
        removeFile(resolvedFile)
        DebugLog.log("backup", "cleaned up inbox file")
    }
}
