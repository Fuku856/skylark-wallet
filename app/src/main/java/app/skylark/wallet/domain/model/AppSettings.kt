package app.skylark.wallet.domain.model

data class AppSettings(
    /** サイトの利用規約に同意済みか。同意済みのときだけ照会でき、入力画面の同意欄にチェックを入れる。 */
    val termsAgreed: Boolean = false,
    /** 初回の規約同意画面を表示済みか。 */
    val termsPrompted: Boolean = false,
    val biometricLock: Boolean = false,
    val autoBrightness: Boolean = true,
    val expiryNotification: Boolean = false,
    val themeMode: ThemeMode = ThemeMode.SYSTEM,
    /** ホームのバーコードボタンから開いたときの並び順。 */
    val barcodeOrder: BarcodeOrder = BarcodeOrder.EXPIRY,
    /** 照会の診断ログを logcat に出すか。 */
    val debugLog: Boolean = false,
)

/** 画面の明暗。SYSTEM は端末の設定に従う。 */
enum class ThemeMode { SYSTEM, LIGHT, DARK }

/** バーコードを続けて表示するときの並び順。EXPIRY は期限の近い順、BALANCE は残高の少ない順。 */
enum class BarcodeOrder { EXPIRY, BALANCE }
