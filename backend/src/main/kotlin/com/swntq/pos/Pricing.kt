package com.swntq.pos

/**
 * Order arithmetic, in piastres. The Flutter apps run the same rules (packages/swntq_core/lib/src/pos/pricing.dart)
 * to show totals while offline; the server's result is the one that counts.
 *
 *  line total     = unit price x qty - line discount (rounded half up)
 *  subtotal       = sum of line totals
 *  order discount = subtotal x discount % (rounded half up)
 *  service charge = (subtotal - order discount) x service % for dine-in only
 *  prices include VAT:  total = net + service; VAT = total x rate / (100% + rate)  (the VAT inside the total)
 *  prices before VAT:   VAT = (net + service) x rate; total = net + service + VAT
 */
object Pricing {
    fun pct(amount: Long, bps: Int): Long = if (bps == 0) 0 else Math.floorDiv(amount * bps + 5_000, 10_000L)

    fun lineTotal(unitPrice: Long, qty: Int, discountBps: Int): Long {
        val gross = unitPrice * qty
        return gross - pct(gross, discountBps)
    }

    data class Totals(val subtotal: Long, val discount: Long, val serviceCharge: Long, val tax: Long, val total: Long)

    fun totals(lineTotals: List<Long>, discountBps: Int, dineIn: Boolean, s: PosSettings): Totals {
        val subtotal = lineTotals.sum()
        val discount = pct(subtotal, discountBps)
        val net = subtotal - discount
        val service = if (dineIn) pct(net, s.serviceBps) else 0
        return if (s.pricesIncludeTax) {
            val total = net + service
            val tax = if (s.taxBps == 0) 0 else Math.floorDiv(total * s.taxBps + (10_000L + s.taxBps) / 2, 10_000L + s.taxBps)
            Totals(subtotal, discount, service, tax, total)
        } else {
            val tax = pct(net + service, s.taxBps)
            Totals(subtotal, discount, service, tax, net + service + tax)
        }
    }

    /** Equal split: what each of [parts] guests pays; the first parts absorb the leftover piastres. */
    fun splitEvenly(amount: Long, parts: Int): List<Long> {
        require(parts in 1..50)
        val base = amount / parts
        val extra = (amount % parts).toInt()
        return List(parts) { i -> base + if (i < extra) 1 else 0 }
    }
}
