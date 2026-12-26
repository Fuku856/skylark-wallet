package app.skylark.wallet.domain.model

/** ホームの区分（未使用・使用済み）と並び順。バーコード画面もこれに合わせて券を並べる。 */
data class VoucherSections(
    /** 未使用の券（期限の近い順）。 */
    val active: List<Voucher>,
    /** 残高0円の券（新しく登録したものほど前）。 */
    val used: List<Voucher>,
) {
    /**
     * バーコード画面で並べる券。
     * [initialId] があればその券1枚のみ（バーコード13桁がある場合）を返す。
     * 無ければ未使用かつ期限内の券を [order] の順で返す（期限切れの券は出さない）。
     */
    fun barcodeList(
        initialId: String?,
        now: Long,
        order: BarcodeOrder = BarcodeOrder.EXPIRY,
    ): List<Voucher> {
        if (initialId != null) {
            return (active + used).filter { it.id == initialId && it.barcode13 != null }
        }
        return active
            .filter { it.barcode13 != null && !it.isExpired(now) }
            .sortedWith(
                when (order) {
                    BarcodeOrder.EXPIRY -> Voucher.ExpiryOrder
                    BarcodeOrder.BALANCE -> Voucher.BalanceOrder
                },
            )
    }

    companion object {
        /** [vouchers] を [ids] の順に並べ直す。[ids] に無い券は元の順のまま後ろに付ける。 */
        fun keepOrder(vouchers: List<Voucher>, ids: List<String>): List<Voucher> {
            val positions = ids.withIndex().associate { (index, id) -> id to index }
            return vouchers.sortedBy { positions[it.id] ?: Int.MAX_VALUE }
        }

        fun of(vouchers: List<Voucher>): VoucherSections = VoucherSections(
            active = vouchers.filterNot { it.isUsed }.sortedWith(Voucher.ExpiryOrder),
            used = vouchers.filter { it.isUsed }.sortedByDescending { it.createdAt },
        )
    }
}
