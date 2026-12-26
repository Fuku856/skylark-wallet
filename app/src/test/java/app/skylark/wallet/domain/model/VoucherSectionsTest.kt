package app.skylark.wallet.domain.model

import org.junit.Assert.assertEquals
import org.junit.Test

class VoucherSectionsTest {

    private val now = 1_800_000_000_000L
    private val day = Voucher.DAY_MILLIS

    private fun voucher(id: String, balance: Int?, expiryAt: Long?, createdAt: Long, barcode: Boolean = true) = Voucher(
        id = id, code9 = "ABC123XYZ", barcode13 = if (barcode) "4900000000000" else null, balance = balance,
        expiryAt = expiryAt, balanceCheckedAt = null, lastUpdatedAt = now, memo = "", createdAt = createdAt,
        hasResultHtml = false, lastError = null,
    )

    private val soon = voucher("soon", 1000, now + 3 * day, createdAt = 3)
    private val later = voucher("later", 500, now + 30 * day, createdAt = 1)
    private val expired = voucher("expired", 500, now - day, createdAt = 2)
    private val usedOld = voucher("usedOld", 0, now + 1 * day, createdAt = 4)
    private val usedNew = voucher("usedNew", 0, now + 50 * day, createdAt = 5)
    private val usedNoBarcode = voucher("usedNoBarcode", 0, now + 2 * day, createdAt = 6, barcode = false)

    private val sections = VoucherSections.of(listOf(usedNew, later, usedNoBarcode, expired, soon, usedOld))

    private fun barcodeIds(initialId: String?, order: BarcodeOrder) =
        sections.barcodeList(initialId, now, order).map { it.id }

    @Test
    fun `active is ordered by expiry and used by newest registration first`() {
        assertEquals(listOf("expired", "soon", "later"), sections.active.map { it.id })
        assertEquals(listOf("usedNoBarcode", "usedNew", "usedOld"), sections.used.map { it.id })
    }

    @Test
    fun `barcode button shows usable vouchers only`() {
        assertEquals(listOf("soon", "later"), sections.barcodeList(null, now).map { it.id })
    }

    @Test
    fun `barcode button can order by balance`() {
        assertEquals(listOf("later", "soon"), barcodeIds(null, BarcodeOrder.BALANCE))
    }

    @Test
    fun `same balance is ordered by expiry`() {
        val sameBalance = voucher("sameBalance", 500, now + 10 * day, createdAt = 7)
        val list = VoucherSections.of(listOf(soon, later, sameBalance)).barcodeList(null, now, BarcodeOrder.BALANCE)
        assertEquals(listOf("sameBalance", "later", "soon"), list.map { it.id })
    }

    @Test
    fun `unknown balance comes last in balance order`() {
        val unknown = voucher("unknown", null, now + day, createdAt = 7)
        val list = VoucherSections.of(listOf(unknown, soon, later)).barcodeList(null, now, BarcodeOrder.BALANCE)
        assertEquals(listOf("later", "soon", "unknown"), list.map { it.id })
    }

    @Test
    fun `balance order does not affect barcode opened from a voucher`() {
        assertEquals(listOf("soon"), barcodeIds("soon", BarcodeOrder.BALANCE))
        assertEquals(listOf("usedNew"), barcodeIds("usedNew", BarcodeOrder.BALANCE))
    }

    @Test
    fun `keepOrder keeps the opened order after balances change`() {
        val updated = VoucherSections.of(listOf(soon.copy(balance = 100), later))
            .barcodeList(null, now, BarcodeOrder.BALANCE)
        assertEquals(listOf("soon", "later"), updated.map { it.id })
        assertEquals(listOf("later", "soon"), VoucherSections.keepOrder(updated, listOf("later", "soon")).map { it.id })
    }

    @Test
    fun `keepOrder drops missing vouchers and appends new ones`() {
        assertEquals(
            listOf("later", "soon", "expired"),
            VoucherSections.keepOrder(listOf(soon, expired, later), listOf("gone", "later", "soon")).map { it.id },
        )
    }

    @Test
    fun `barcode from used voucher shows that voucher only`() {
        assertEquals(listOf("usedNew"), sections.barcodeList("usedNew", now).map { it.id })
    }

    @Test
    fun `barcode from active voucher shows that voucher only`() {
        assertEquals(listOf("expired"), sections.barcodeList("expired", now).map { it.id })
    }

    @Test
    fun `barcode from voucher without barcode returns empty`() {
        assertEquals(emptyList<String>(), sections.barcodeList("usedNoBarcode", now).map { it.id })
    }

    @Test
    fun `barcode button shows nothing when only expired vouchers remain`() {
        val onlyExpired = VoucherSections.of(listOf(expired, usedOld))
        assertEquals(emptyList<String>(), onlyExpired.barcodeList(null, now).map { it.id })
    }
}
