package app.skylark.wallet.ui.barcode

import androidx.lifecycle.SavedStateHandle
import app.skylark.wallet.domain.model.BarcodeOrder
import app.skylark.wallet.domain.model.Voucher
import app.skylark.wallet.domain.model.VoucherSections
import org.junit.Assert.assertEquals
import org.junit.Test

class OpenedOrderTest {

    private val now = 1_800_000_000_000L

    private fun voucher(id: String, balance: Int) = Voucher(
        id = id, code9 = "ABC123XYZ", barcode13 = "4900000000000", balance = balance,
        expiryAt = now + Voucher.DAY_MILLIS, balanceCheckedAt = null, lastUpdatedAt = now, memo = "",
        createdAt = 0, hasResultHtml = false, lastError = null,
    )

    private fun byBalance(vararg vouchers: Voucher) =
        VoucherSections.of(vouchers.toList()).barcodeList(null, now, BarcodeOrder.BALANCE)

    private val before = byBalance(voucher("a", 300), voucher("b", 500), voucher("c", 1000))

    /** 最後の券の残高が減り、残高の少ない順では先頭になる。 */
    private val after = byBalance(voucher("a", 300), voucher("b", 500), voucher("c", 200))

    @Test
    fun `order is kept after balance changes`() {
        val order = OpenedOrder(SavedStateHandle())
        assertEquals(listOf("a", "b", "c"), order.apply(before).map { it.id })
        assertEquals(listOf("c", "a", "b"), after.map { it.id })
        assertEquals(listOf("a", "b", "c"), order.apply(after).map { it.id })
    }

    @Test
    fun `order is kept after process recreation`() {
        val saved = SavedStateHandle()
        OpenedOrder(saved).apply(before)
        val restored = SavedStateHandle(saved.keys().associateWith { saved.get<Any>(it) })
        assertEquals(listOf("a", "b", "c"), OpenedOrder(restored).apply(after).map { it.id })
    }

    @Test
    fun `newly opened screen uses the latest order`() {
        OpenedOrder(SavedStateHandle()).apply(before)
        assertEquals(listOf("c", "a", "b"), OpenedOrder(SavedStateHandle()).apply(after).map { it.id })
    }
}
