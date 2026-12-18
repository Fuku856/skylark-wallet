package app.skylark.wallet.ui.barcode

import androidx.lifecycle.SavedStateHandle
import app.skylark.wallet.domain.model.Voucher
import app.skylark.wallet.domain.model.VoucherSections

/**
 * バーコード画面を開いた時点の券の並び。
 * 表示中に残高や期限が更新されても、見ている券が別の券に入れ替わらないようこの順を保つ。
 * ページ番号はプロセスが終了しても復元されるので、並びも [savedState] に残して復帰後にずれないようにする。
 */
internal class OpenedOrder(private val savedState: SavedStateHandle) {

    /** 最初に渡された券の並びを覚え、以降はその順に並べ直して返す。 */
    fun apply(vouchers: List<Voucher>): List<Voucher> {
        val opened = savedState.get<ArrayList<String>>(KEY)
        val list = if (opened == null) vouchers else VoucherSections.keepOrder(vouchers, opened)
        savedState[KEY] = list.mapTo(ArrayList()) { it.id }
        return list
    }

    private companion object {
        const val KEY = "opened_order"
    }
}
