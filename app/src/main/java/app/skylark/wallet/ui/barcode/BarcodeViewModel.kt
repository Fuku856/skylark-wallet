package app.skylark.wallet.ui.barcode

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.skylark.wallet.data.local.prefs.SettingsRepository
import app.skylark.wallet.domain.model.Voucher
import app.skylark.wallet.domain.model.VoucherSections
import app.skylark.wallet.domain.repository.VoucherRepository
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import javax.inject.Inject

@HiltViewModel
class BarcodeViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    repository: VoucherRepository,
    settingsRepository: SettingsRepository,
) : ViewModel() {

    private val initialId: String? = savedStateHandle.get<String>(ARG_ID)?.ifBlank { null }

    /**
     * 最初に表示したときの券の並び。
     * 表示中に残高や期限が更新されても、見ている券が別の券に入れ替わらないようこの順を保つ。
     */
    private var openedOrder: List<String>? = null

    data class UiState(
        val loading: Boolean = true,
        val vouchers: List<Voucher> = emptyList(),
        val initialPage: Int = 0,
        val autoBrightness: Boolean = true,
    )

    val state: StateFlow<UiState> = combine(repository.observeVouchers(), settingsRepository.settings) { all, settings ->
        // 券から開いたときはホームと同じ区分・同じ順、バーコードボタンから開いたときは設定の順で並べる
        val sorted = VoucherSections.of(all).barcodeList(initialId, System.currentTimeMillis(), settings.barcodeOrder)
        val list = openedOrder?.let { VoucherSections.keepOrder(sorted, it) } ?: sorted
        openedOrder = list.map { it.id }
        UiState(
            loading = false,
            vouchers = list,
            initialPage = list.indexOfFirst { it.id == initialId }.coerceAtLeast(0),
            autoBrightness = settings.autoBrightness,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), UiState())

    companion object {
        const val ARG_ID = "id"
    }
}
