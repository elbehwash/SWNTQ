package com.swntq.settlement

import com.swntq.common.args
import com.swntq.common.CAIRO
import com.swntq.ledger.AccountType
import com.swntq.ledger.EntryRequest
import com.swntq.ledger.Leg
import com.swntq.ledger.LedgerService
import com.swntq.ledger.OwnerType
import com.swntq.ledger.PlatformAccounts
import com.swntq.ledger.Side
import com.swntq.merchant.MerchantService
import com.swntq.rails.PayoutRequest
import com.swntq.rails.RailClient
import com.swntq.rails.RailResult
import com.swntq.rails.RailsProperties
import org.slf4j.LoggerFactory
import org.springframework.format.annotation.DateTimeFormat
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Service
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import java.sql.Date
import java.sql.Timestamp
import java.time.Clock
import java.time.LocalDate
import java.util.UUID

data class SettlementReport(
    val date: LocalDate,
    val merchantsSettled: Int,
    val paymentsSettled: Int,
    val grossAmount: Long,
    val feeAmount: Long,
    val egyptPostShare: Long,
    val swntqShare: Long,
    val payoutsPaid: Int,
    val payoutsFailed: Int,
    val exceptions: List<String>,
)

/**
 * End-of-day settlement for one business day (Cairo time):
 *  1. move each merchant's day of payments from PENDING to AVAILABLE (net of fees);
 *  2. split the day's fees between SWNTQ and Egypt Post;
 *  3. pay each merchant's AVAILABLE balance out through Egypt Post;
 *  4. reconcile against Egypt Post's settlement file.
 * Every step is idempotent, so a crashed run can simply be run again.
 */
@Service
class SettlementService(
    private val jdbc: JdbcClient,
    private val ledger: LedgerService,
    private val merchants: MerchantService,
    private val rails: RailClient,
    private val railsProps: RailsProperties,
    private val tx: TransactionTemplate,
    private val clock: Clock,
) {
    private val log = LoggerFactory.getLogger(javaClass)

    @Scheduled(cron = "\${swntq.settlement.cron:0 10 0 * * *}", zone = "Africa/Cairo")
    fun nightly() {
        val date = LocalDate.now(clock.withZone(CAIRO)).minusDays(1)
        try { run(date) } catch (e: Exception) { log.error("Settlement for {} failed", date, e) }
    }

    fun run(date: LocalDate): SettlementReport {
        val from = Timestamp.from(date.atStartOfDay(CAIRO).toInstant())
        val to = Timestamp.from(date.plusDays(1).atStartOfDay(CAIRO).toInstant())
        jdbc.sql("INSERT INTO settlement_batch (id, business_date, status) VALUES (?, ?, 'RUNNING') ON CONFLICT (business_date) DO NOTHING")
            .args(UUID.randomUUID(), Date.valueOf(date)).update()
        val batchId = jdbc.sql("SELECT id FROM settlement_batch WHERE business_date = ?").param(Date.valueOf(date))
            .query(UUID::class.java).single()!!

        // 1. pending -> available, per merchant
        val perMerchant = jdbc.sql(
            """SELECT merchant_id, COUNT(*), SUM(amount), SUM(fee) FROM payment
               WHERE settled_on IS NULL AND status = 'COMPLETED' AND created_at >= ? AND created_at < ?
               GROUP BY merchant_id""",
        ).args(from, to).query { rs, _ -> listOf(rs.getObject(1, UUID::class.java), rs.getInt(2), rs.getLong(3), rs.getLong(4)) }.list()

        var payments = 0; var gross = 0L; var fees = 0L
        for (row in perMerchant) {
            val merchantId = row[0] as UUID
            val net = (row[2] as Long) - (row[3] as Long)
            tx.executeWithoutResult {
                if (net > 0) {
                    ledger.post(
                        EntryRequest(
                            "SETTLE", "settle:$date:$merchantId",
                            listOf(
                                Leg(ledger.accountId(OwnerType.MERCHANT, merchantId, AccountType.MERCHANT_PENDING)!!, Side.DEBIT, net),
                                Leg(ledger.accountId(OwnerType.MERCHANT, merchantId, AccountType.MERCHANT_AVAILABLE)!!, Side.CREDIT, net),
                            ),
                            reference = batchId.toString(), description = "Settlement $date",
                        ),
                    )
                }
                jdbc.sql("UPDATE payment SET settled_on = ? WHERE merchant_id = ? AND settled_on IS NULL AND status = 'COMPLETED' AND created_at >= ? AND created_at < ?")
                    .args(Date.valueOf(date), merchantId, from, to).update()
            }
            payments += row[1] as Int; gross += row[2] as Long; fees += row[3] as Long
        }

        // 2. fee split for everything settled on this date (computed from the payments, so re-runs agree)
        val dayFees = jdbc.sql("SELECT COALESCE(SUM(fee), 0) FROM payment WHERE settled_on = ?").param(Date.valueOf(date))
            .query(Long::class.java).single()
        val egyptPostShare = dayFees * railsProps.egyptPost.feeShareBps / 10_000
        val swntqShare = dayFees - egyptPostShare
        if (dayFees > 0) {
            tx.executeWithoutResult {
                ledger.post(
                    EntryRequest(
                        "FEE_SPLIT", "feesplit:$date",
                        listOfNotNull(
                            Leg(PlatformAccounts.FEE_REVENUE, Side.DEBIT, dayFees),
                            egyptPostShare.takeIf { it > 0 }?.let { Leg(PlatformAccounts.EGYPT_POST_PAYABLE, Side.CREDIT, it) },
                            swntqShare.takeIf { it > 0 }?.let { Leg(PlatformAccounts.SWNTQ_REVENUE, Side.CREDIT, it) },
                        ),
                        description = "Fee split $date",
                    ),
                )
            }
        }

        // 3. payouts of each merchant's available balance
        var paid = 0; var failed = 0
        val merchantIds = jdbc.sql("SELECT id FROM merchant").query(UUID::class.java).list().filterNotNull()
        for (merchantId in merchantIds) {
            val available = ledger.accountId(OwnerType.MERCHANT, merchantId, AccountType.MERCHANT_AVAILABLE) ?: continue
            val already = jdbc.sql("SELECT status FROM merchant_payout WHERE batch_id = ? AND merchant_id = ?")
                .args(batchId, merchantId).query(String::class.java).optional().orElse(null)
            if (already == "PAID") continue
            val amount = ledger.balance(available)
            if (amount <= 0) continue
            val m = merchants.find(merchantId)!!
            val payoutId = UUID.randomUUID()
            jdbc.sql(
                """INSERT INTO merchant_payout (id, batch_id, merchant_id, amount, status) VALUES (?, ?, ?, ?, 'PENDING')
                   ON CONFLICT (batch_id, merchant_id) DO UPDATE SET amount = EXCLUDED.amount""",
            ).args(payoutId, batchId, merchantId, amount).update()
            when (val r = rails.requestPayout(PayoutRequest("payout:$batchId:$merchantId:$amount", merchantId, m.payoutIban, amount, date))) {
                is RailResult.Success -> {
                    tx.executeWithoutResult {
                        ledger.post(
                            EntryRequest(
                                "PAYOUT", "payout:$batchId:$merchantId:$amount",
                                listOf(Leg(available, Side.DEBIT, amount), Leg(PlatformAccounts.FUNDING_FLOAT, Side.CREDIT, amount)),
                                reference = r.value.externalRef, description = "Payout $date",
                            ),
                        )
                        jdbc.sql("UPDATE merchant_payout SET status = 'PAID', external_ref = ? WHERE batch_id = ? AND merchant_id = ?")
                            .args(r.value.externalRef, batchId, merchantId).update()
                    }
                    paid++
                }
                else -> {
                    jdbc.sql("UPDATE merchant_payout SET status = 'FAILED' WHERE batch_id = ? AND merchant_id = ?")
                        .args(batchId, merchantId).update()
                    failed++
                }
            }
        }

        // 4. reconciliation
        val exceptions = reconcile(date, batchId)
        jdbc.sql(
            """UPDATE settlement_batch SET status = ?, payments_count = payments_count + ?, gross_amount = gross_amount + ?,
               fee_amount = fee_amount + ? WHERE id = ?""",
        ).args(if (exceptions.isEmpty() && failed == 0) "COMPLETED" else "NEEDS_REVIEW", payments, gross, fees, batchId).update()

        return SettlementReport(date, perMerchant.size, payments, gross, fees, egyptPostShare, swntqShare, paid, failed, exceptions)
    }

    /** Matches our payouts against Egypt Post's file, and our float against Egypt Post's balance. */
    fun reconcile(date: LocalDate, batchId: UUID): List<String> {
        val problems = mutableListOf<String>()
        val file = when (val r = rails.fetchSettlementFile(date)) {
            is RailResult.Success -> r.value
            else -> { problems += "Settlement file unavailable: $r"; null }
        }
        if (file != null) {
            val theirs = file.lines.filter { it.kind == "PAYOUT" }.associateBy { it.externalRef }
            val ours = jdbc.sql("SELECT external_ref, amount FROM merchant_payout WHERE batch_id = ? AND status = 'PAID'")
                .param(batchId).query { rs, _ -> rs.getString(1) to rs.getLong(2) }.list().toMap()
            for ((ref, amount) in ours) {
                val t = theirs[ref]
                if (t == null) problems += "Payout $ref missing from Egypt Post file"
                else if (t.amount != amount) problems += "Payout $ref amount differs: ours $amount, Egypt Post ${t.amount}"
            }
            for (ref in theirs.keys - ours.keys) problems += "Egypt Post payout $ref not in our ledger"

            // Every top-up Egypt Post confirmed must be credited to a wallet; a PENDING one is resolved from here.
            val credited = jdbc.sql("SELECT external_ref FROM topup WHERE status = 'COMPLETED' AND external_ref IS NOT NULL")
                .query(String::class.java).list().filterNotNull().toSet()
            for (line in file.lines.filter { it.kind == "TOPUP" && it.externalRef !in credited }) {
                problems += "Egypt Post top-up ${line.externalRef} (${line.amount}) not credited to any wallet"
            }

            val float = ledger.balance(PlatformAccounts.FUNDING_FLOAT)
            if (float != file.closingFloatBalance) {
                problems += "Float differs: ledger $float, Egypt Post ${file.closingFloatBalance}"
            }
        }
        val (debits, credits) = ledger.trialBalance()
        if (debits != credits) problems += "Ledger out of balance: debits $debits, credits $credits"

        for (p in problems) {
            jdbc.sql("INSERT INTO reconciliation_exception (id, business_date, kind, detail) VALUES (?, ?, 'MISMATCH', ?)")
                .args(UUID.randomUUID(), Date.valueOf(date), p).update()
            log.warn("Reconciliation {}: {}", date, p)
        }
        return problems
    }
}

@RestController
@RequestMapping("/v1/admin/settlement")
class SettlementController(private val settlement: SettlementService) {
    @PostMapping("/run")
    fun run(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) date: LocalDate) = settlement.run(date)
}
