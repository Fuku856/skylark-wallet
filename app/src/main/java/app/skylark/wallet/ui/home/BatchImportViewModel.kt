package app.skylark.wallet.ui.home

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.skylark.wallet.diagnostics.DebugLog
import app.skylark.wallet.domain.model.CodeExtractor
import app.skylark.wallet.domain.usecase.RegisterVouchersUseCase
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import javax.inject.Inject

/**
 * 共有されたテキストと、一括登録シートの状態。
 *
 * ロックするとホーム画面ごと作り直されるので、確認中の内容を失わないよう Activity スコープで使う。
 * ご優待番号を含むため、savedInstanceState には保存しない（プロセスが終了したら失われる）。
 */
@HiltViewModel
class BatchImportViewModel @Inject constructor(
    private val registerVouchers: RegisterVouchersUseCase,
) : ViewModel() {

    data class Preview(
        val candidates: List<String>,
        val duplicateCount: Int,
        /** 一度に登録できる上限を超えたため候補に入れなかった件数。 */
        val omittedCount: Int = 0,
        val selected: Set<String> = candidates.toSet(),
        val memo: String = "",
        val registering: Boolean = false,
        /** 直前の登録に失敗したか。 */
        val failed: Boolean = false,
    )

    data class Registered(
        val voucherIds: List<String>,
        val skippedDuplicate: Int,
        val startRefresh: Boolean,
    )

    /** まだ処理していない共有テキスト。ロックの解除や規約の確認が済むまで待つ。 */
    var sharedText by mutableStateOf<String?>(null)

    /** 一括登録シートで確認中の内容。null ならシートを出さない。 */
    var preview by mutableStateOf<Preview?>(null)
        private set

    private val _registered = Channel<Registered>(Channel.BUFFERED)
    val registered = _registered.receiveAsFlow()

    private var registerJob: Job? = null

    /** 候補があれば一括登録シートを開く。結果は、候補が無かったときの案内のために返す。 */
    suspend fun open(rawText: String, memo: String = ""): Preview {
        val extracted = withContext(Dispatchers.Default) { CodeExtractor.extract(rawText) }
        // 登録中の内容を差し替えない。登録済みの判定も、終わってから行う
        registerJob?.join()
        val classified = registerVouchers.classify(extracted, limit = MAX_BATCH)
        val opened = Preview(
            candidates = classified.candidates,
            duplicateCount = classified.duplicateCount,
            omittedCount = classified.omittedCount,
            memo = memo,
        )
        if (opened.candidates.isNotEmpty()) preview = opened
        return opened
    }

    fun select(selected: Set<String>) {
        preview = preview?.copy(selected = selected)
    }

    fun updateMemo(memo: String) {
        preview = preview?.copy(memo = memo)
    }

    /** 登録中は閉じない（終わると自動で閉じる）。 */
    fun close() {
        if (preview?.registering != true) preview = null
    }

    /**
     * 選択中の番号を登録する。途中でシートや画面が無くなっても最後まで行い、結果を [registered] に流す。
     * 失敗したときは選択とメモを残したままシートに知らせ、やり直せるようにする。
     */
    fun register(startRefresh: Boolean) {
        val target = preview ?: return
        if (target.registering || target.selected.isEmpty()) return
        preview = target.copy(registering = true, failed = false)
        registerJob = viewModelScope.launch {
            try {
                val result = registerVouchers(target.candidates.filter { it in target.selected }, target.memo)
                preview = null
                _registered.send(
                    Registered(result.registered.map { it.id }, result.skippedDuplicate, startRefresh),
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DebugLog.error("voucher", "batch register failed", e)
                preview = target.copy(registering = false, failed = true)
            }
        }
    }

    companion object {
        /** 一度にまとめて登録できる件数。 */
        const val MAX_BATCH = 100
    }
}
