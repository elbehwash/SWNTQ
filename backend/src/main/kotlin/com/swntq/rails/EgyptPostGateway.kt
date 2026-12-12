package com.swntq.rails

import java.time.LocalDate
import java.util.UUID

/**
 * Everything SWNTQ needs from Egypt Post, the licensed holder of customer funds.
 *
 * The rest of the system depends only on this interface. Today it is served by [MockEgyptPostGateway];
 * when Egypt Post shares its API, a live implementation is added and selected with
 * `swntq.rails.egypt-post.mode=live`. Both must pass the same contract tests (EgyptPostContractTest).
 *
 * Rules for implementations:
 *  - every call carries an idempotency key; repeating a call with the same key must not repeat its effect;
 *  - never throw for business outcomes: return [RailResult.Declined];
 *  - throw or time out only for technical failures (they become [RailResult.Unavailable] in [RailClient]).
 */
interface EgyptPostGateway {
    fun openWallet(req: OpenWalletRequest): RailResult<ExternalWalletRef>
    fun verifyKyc(req: KycRequest): RailResult<KycDecision>
    fun confirmTopUp(req: TopUpRequest): RailResult<TopUpConfirmation>
    fun requestPayout(req: PayoutRequest): RailResult<PayoutReceipt>
    fun fetchSettlementFile(date: LocalDate): RailResult<SettlementFile>
    fun health(): RailHealth
}

sealed interface RailResult<out T> {
    data class Success<T>(val value: T) : RailResult<T>
    data class Declined(val code: String, val reason: String) : RailResult<Nothing>
    data class Unavailable(val reason: String) : RailResult<Nothing>
}

data class OpenWalletRequest(val idempotencyKey: String, val userId: UUID, val phone: String, val fullName: String?)
data class ExternalWalletRef(val walletRef: String)

data class KycRequest(val idempotencyKey: String, val userId: UUID, val nationalId: String, val fullName: String)
data class KycDecision(val approved: Boolean, val tier: Int, val reason: String?)

enum class TopUpMethod { POST_OFFICE_CASH, CARD, BANK_TRANSFER }
data class TopUpRequest(
    val idempotencyKey: String, val walletRef: String, val amount: Long, val method: TopUpMethod,
)
data class TopUpConfirmation(val externalRef: String, val amount: Long)

data class PayoutRequest(
    val idempotencyKey: String, val merchantId: UUID, val destinationIban: String?, val amount: Long,
    val businessDate: LocalDate,
)
data class PayoutReceipt(val externalRef: String, val amount: Long)

data class SettlementLine(val externalRef: String, val kind: String, val amount: Long)
data class SettlementFile(val date: LocalDate, val lines: List<SettlementLine>, val closingFloatBalance: Long)

data class RailHealth(val up: Boolean, val detail: String)
