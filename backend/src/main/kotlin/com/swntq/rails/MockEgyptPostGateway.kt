package com.swntq.rails

import org.slf4j.LoggerFactory
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty
import org.springframework.stereotype.Component
import java.time.LocalDate
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong

/**
 * A sandbox stand-in for Egypt Post. It behaves like a careful partner: idempotent, with realistic latency,
 * and with fixed amounts that trigger failures so the apps and tests can exercise every path.
 *
 *  - top-up of EGP 13.13 (1313 piastres) is declined
 *  - top-up or payout of EGP 99.99 (9999 piastres) hangs past the client timeout
 *  - payout of EGP 13.13 is declined
 *  - national ID starting with "000" fails KYC
 *
 * State lives in memory, so it resets when the backend restarts.
 */
@Component
@ConditionalOnProperty(name = ["swntq.rails.egypt-post.mode"], havingValue = "mock", matchIfMissing = true)
class MockEgyptPostGateway(private val props: RailsProperties) : EgyptPostGateway {
    private val log = LoggerFactory.getLogger(javaClass)
    private val seq = AtomicLong(100_000)
    private val wallets = ConcurrentHashMap<String, ExternalWalletRef>()
    private val topUps = ConcurrentHashMap<String, TopUpConfirmation>()
    private val payouts = ConcurrentHashMap<String, Pair<LocalDate, PayoutReceipt>>()
    private val topUpDates = ConcurrentHashMap<String, LocalDate>()
    private val float = AtomicLong(0)

    companion object {
        const val DECLINE_AMOUNT = 1313L
        const val TIMEOUT_AMOUNT = 9999L
    }

    override fun openWallet(req: OpenWalletRequest): RailResult<ExternalWalletRef> {
        latency()
        return RailResult.Success(wallets.computeIfAbsent(req.idempotencyKey) { ExternalWalletRef("EPW-${seq.incrementAndGet()}") })
    }

    override fun verifyKyc(req: KycRequest): RailResult<KycDecision> {
        latency()
        if (req.nationalId.length != 14 || !req.nationalId.all(Char::isDigit)) {
            return RailResult.Declined("invalid_national_id", "National ID must be 14 digits")
        }
        if (req.nationalId.startsWith("000")) return RailResult.Success(KycDecision(false, 1, "ID not matched (mock)"))
        return RailResult.Success(KycDecision(true, 2, null))
    }

    override fun confirmTopUp(req: TopUpRequest): RailResult<TopUpConfirmation> {
        latency()
        topUps[req.idempotencyKey]?.let { return RailResult.Success(it) }
        when (req.amount) {
            DECLINE_AMOUNT -> return RailResult.Declined("funds_not_received", "Egypt Post did not receive the funds (mock)")
            TIMEOUT_AMOUNT -> hang()
        }
        val conf = TopUpConfirmation("EPT-${seq.incrementAndGet()}", req.amount)
        if (topUps.putIfAbsent(req.idempotencyKey, conf) == null) {
            float.addAndGet(req.amount)
            topUpDates[conf.externalRef] = LocalDate.now(com.swntq.common.CAIRO)
        }
        return RailResult.Success(topUps.getValue(req.idempotencyKey))
    }

    override fun requestPayout(req: PayoutRequest): RailResult<PayoutReceipt> {
        latency()
        payouts[req.idempotencyKey]?.let { return RailResult.Success(it.second) }
        when (req.amount) {
            DECLINE_AMOUNT -> return RailResult.Declined("payout_rejected", "Destination account rejected (mock)")
            TIMEOUT_AMOUNT -> hang()
        }
        val receipt = PayoutReceipt("EPP-${seq.incrementAndGet()}", req.amount)
        if (payouts.putIfAbsent(req.idempotencyKey, req.businessDate to receipt) == null) float.addAndGet(-req.amount)
        return RailResult.Success(payouts.getValue(req.idempotencyKey).second)
    }

    override fun fetchSettlementFile(date: LocalDate): RailResult<SettlementFile> {
        latency()
        val lines = payouts.values.filter { it.first == date }
            .map { SettlementLine(it.second.externalRef, "PAYOUT", it.second.amount) } +
            topUps.values.filter { topUpDates[it.externalRef] == date }
                .map { SettlementLine(it.externalRef, "TOPUP", it.amount) }
        return RailResult.Success(SettlementFile(date, lines.sortedBy { it.externalRef }, float.get()))
    }

    override fun health() = RailHealth(true, "mock")

    private fun latency() {
        val ms = props.egyptPost.mockLatencyMs
        if (ms > 0) Thread.sleep(ms)
    }

    /** Simulates Egypt Post not answering: waits past the client timeout, then fails without any effect. */
    private fun hang(): Nothing {
        log.info("Mock Egypt Post: simulating a hang")
        Thread.sleep(props.egyptPost.timeoutMs * 2)
        throw IllegalStateException("simulated Egypt Post hang")
    }
}
