import Foundation
import Observation
import UserNotifications

/// アプリ全体の依存関係コンテナ。
@MainActor
@Observable
public final class AppContainer {
    public let settingsRepository: SettingsRepository
    public let voucherRepository: VoucherRepository
    public let registerVoucher: RegisterVoucherUseCase
    public let registerVouchers: RegisterVouchersUseCase
    public let saveLookupResult: SaveLookupResultUseCase
    public let deleteVoucher: DeleteVoucherUseCase
    public let backupManager: BackupManager
    public let backupViewModel: BackupViewModel
    public let refreshViewModel: RefreshViewModel
    public let lockViewModel: LockViewModel
    public let homeViewModel: HomeViewModel
    public let batchImportViewModel: BatchImportViewModel
    public let notificationScheduler: ExpiryNotificationScheduler
    public let toastCenter: ToastCenter
    public var startupError: String?
    private let notificationDelegate = ExpiryNotificationDelegate()

    public init() {
        let settings = SettingsRepository()
        self.settingsRepository = settings

        let db: AppDatabase
        let cipher: any StringCipher
        do {
            let openedDb = try AppDatabase.openDefault()
            let openedCipher = try KeychainAeadCipher.createDefault()
            db = openedDb
            cipher = openedCipher
        } catch {
            DebugLog.error("app", "init failed, falling back to in-memory", error: error)
            self.startupError = "端末ストレージの初期化に失敗しました（一時メモリモードで起動中）。"
            db = try! AppDatabase.inMemory()
            cipher = KeychainAeadCipher(key: .init(size: .bits256))
        }

        let repo = VoucherRepository(database: db, cipher: cipher)
        self.voucherRepository = repo
        let regOne = RegisterVoucherUseCase(repository: repo)
        let regMany = RegisterVouchersUseCase(repository: repo)
        let saveUseCase = SaveLookupResultUseCase(repository: repo)
        let delUseCase = DeleteVoucherUseCase(repository: repo)
        self.registerVoucher = regOne
        self.registerVouchers = regMany
        self.saveLookupResult = saveUseCase
        self.deleteVoucher = delUseCase
        let backupMgr = BackupManager(repository: repo)
        let lockVM = LockViewModel()
        self.backupManager = backupMgr
        self.refreshViewModel = RefreshViewModel(
            repository: repo,
            saveLookupResult: saveUseCase,
            isTermsAgreed: { settings.settings.termsAgreed }
        )
        self.lockViewModel = lockVM
        self.backupViewModel = BackupViewModel(
            manager: backupMgr,
            authenticate: { [lockVM] in
                lockVM.authenticating = true
                defer { lockVM.authenticating = false }
                return await BiometricAuth.authenticate(reason: "本人確認のため認証してください")
            }
        )
        self.homeViewModel = HomeViewModel(
            repository: repo,
            registerVoucher: regOne,
            deleteVoucher: delUseCase
        )
        self.batchImportViewModel = BatchImportViewModel(registerVouchers: regMany)
        self.notificationScheduler = ExpiryNotificationScheduler(
            repository: repo,
            settingsRepository: settings
        )
        self.toastCenter = ToastCenter()
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }
}
