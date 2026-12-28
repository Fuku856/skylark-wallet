@testable import SkylarkWallet
import Foundation
import XCTest

private final class MockBackupManager: BackupManaging, @unchecked Sendable {
    private let lock = NSLock()
    private var _exportResult: Result<BackupManager.ExportResult, Error>
    private var _importResult: Result<ImportSummary, Error>
    private var _exportCallCount = 0
    private var _importCallCount = 0

    init(
        exportResult: Result<BackupManager.ExportResult, Error> = .success(
            BackupManager.ExportResult(password: "ABCD-EFGH-JKLM-NPQR-STVW", count: 3, data: Data([1, 2, 3]))
        ),
        importResult: Result<ImportSummary, Error> = .success(
            ImportSummary(added: 2, skippedDuplicate: 1, skippedInvalid: 0)
        )
    ) {
        self._exportResult = exportResult
        self._importResult = importResult
    }

    var exportCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _exportCallCount
    }

    var importCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _importCallCount
    }

    func setImportResult(_ result: Result<ImportSummary, Error>) {
        lock.lock()
        _importResult = result
        lock.unlock()
    }

    func createExportData() async throws -> BackupManager.ExportResult {
        lock.lock()
        _exportCallCount += 1
        let result = _exportResult
        lock.unlock()
        return try result.get()
    }

    func importBackup(from url: URL, password: String) async throws -> ImportSummary {
        lock.lock()
        _importCallCount += 1
        let result = _importResult
        lock.unlock()
        return try result.get()
    }
}

final class BackupViewModelTests: XCTestCase {
    @MainActor
    func testExportAuthenticatesAndShowsExporterThenPassword() async {
        let manager = MockBackupManager()
        var authCount = 0
        let vm = BackupViewModel(
            manager: manager,
            authenticate: {
                authCount += 1
                return .success(())
            }
        )

        await vm.startExport()

        XCTAssertEqual(authCount, 1)
        XCTAssertEqual(manager.exportCallCount, 1)
        XCTAssertTrue(vm.showingExporter)
        XCTAssertEqual(vm.pendingExportData, Data([1, 2, 3]))
        XCTAssertNil(vm.displayedExportedPassword)

        vm.clearExportBuffer()
        XCTAssertNil(vm.pendingExportData)

        vm.handleExporterCompletion(.success(URL(fileURLWithPath: "/tmp/out.skwb")))
        XCTAssertFalse(vm.showingExporter)
        XCTAssertEqual(vm.displayedExportedPassword?.password, "ABCD-EFGH-JKLM-NPQR-STVW")
        XCTAssertEqual(vm.displayedExportedPassword?.count, 3)

        vm.dismissExportedPassword()
        XCTAssertNil(vm.displayedExportedPassword)
    }

    @MainActor
    func testExportCancelledAuthDoesNotShowError() async {
        let manager = MockBackupManager()
        let vm = BackupViewModel(
            manager: manager,
            authenticate: { .failure(.cancelled) }
        )

        await vm.startExport()

        XCTAssertEqual(manager.exportCallCount, 0)
        XCTAssertFalse(vm.showingExporter)
        XCTAssertNil(vm.alertMessage)
    }

    @MainActor
    func testExportUnavailableAuthShowsError() async {
        let manager = MockBackupManager()
        let vm = BackupViewModel(
            manager: manager,
            authenticate: { .failure(.unavailable("パスコード未設定")) }
        )

        await vm.startExport()

        XCTAssertEqual(manager.exportCallCount, 0)
        XCTAssertFalse(vm.showingExporter)
        XCTAssertEqual(vm.alertMessage?.title, "バックアップ")
        XCTAssertEqual(vm.alertMessage?.message, "パスコード未設定")
    }

    @MainActor
    func testExporterUserCancelledDoesNotShowError() async {
        let manager = MockBackupManager()
        let vm = BackupViewModel(
            manager: manager,
            authenticate: { .success(()) }
        )

        await vm.startExport()
        vm.handleExporterCompletion(.failure(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)))

        XCTAssertFalse(vm.showingExporter)
        XCTAssertNil(vm.pendingExportData)
        XCTAssertNil(vm.displayedExportedPassword)
        XCTAssertNil(vm.alertMessage)
    }

    @MainActor
    func testImportWrongPasswordKeepsPendingImportAndSetsErrorFlag() async {
        let manager = MockBackupManager(importResult: .failure(BackupError.wrongPasswordOrCorrupted))
        let vm = BackupViewModel(
            manager: manager,
            authenticate: { .success(()) }
        )
        let url = URL(fileURLWithPath: "/tmp/test.skwb")
        vm.selectImportFile(url)

        await vm.submitImport(password: "ABCD-EFGH-JKLM-NPQR-STVW")

        XCTAssertEqual(vm.pendingImport?.url, url)
        XCTAssertEqual(vm.pendingImport?.wrongPassword, true)
        XCTAssertNil(vm.alertMessage)

        vm.clearImportError()
        XCTAssertEqual(vm.pendingImport?.wrongPassword, false)
    }

    @MainActor
    func testImportSuccessClosesSheetAndShowsSummary() async {
        let manager = MockBackupManager(
            importResult: .success(ImportSummary(added: 2, skippedDuplicate: 1, skippedInvalid: 3))
        )
        let vm = BackupViewModel(
            manager: manager,
            authenticate: { .success(()) }
        )
        vm.selectImportFile(URL(fileURLWithPath: "/tmp/test.skwb"))

        await vm.submitImport(password: "ABCD-EFGH-JKLM-NPQR-STVW")

        XCTAssertNil(vm.pendingImport)
        XCTAssertEqual(vm.alertMessage?.title, "復元しました")
        XCTAssertTrue(vm.alertMessage?.message.contains("2 枚の優待券を追加しました。") == true)
        XCTAssertTrue(vm.alertMessage?.message.contains("登録済みの 1 枚は飛ばしました。") == true)
        XCTAssertTrue(vm.alertMessage?.message.contains("ご優待番号が正しくない 3 枚は飛ばしました。") == true)
    }

    @MainActor
    func testImportNotBackupAndUnsupportedVersionShowSpecificErrors() async {
        let manager = MockBackupManager(importResult: .failure(BackupError.notBackupFile))
        let vm = BackupViewModel(
            manager: manager,
            authenticate: { .success(()) }
        )

        vm.selectImportFile(URL(fileURLWithPath: "/tmp/other.dat"))
        await vm.submitImport(password: "ABCD-EFGH-JKLM-NPQR-STVW")
        XCTAssertNil(vm.pendingImport)
        XCTAssertEqual(vm.alertMessage?.message, "このアプリのバックアップファイルではありません。")

        manager.setImportResult(.failure(BackupError.unsupportedVersion))
        vm.dismissAlert()
        vm.selectImportFile(URL(fileURLWithPath: "/tmp/new.skwb"))
        await vm.submitImport(password: "ABCD-EFGH-JKLM-NPQR-STVW")
        XCTAssertNil(vm.pendingImport)
        XCTAssertEqual(
            vm.alertMessage?.message,
            "新しいバージョンのアプリで作成されたファイルです。アプリを更新してから読み込んでください。"
        )
    }
}
