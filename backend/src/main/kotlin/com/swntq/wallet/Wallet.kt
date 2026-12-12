package com.swntq.wallet

import com.swntq.common.args
import com.swntq.common.BadRequest
import com.swntq.common.Money
import com.swntq.common.PartnerUnavailable
import com.swntq.common.Unprocessable
import com.swntq.identity.DeviceSignatureVerifier
import com.swntq.identity.UserRepository
import com.swntq.identity.caller
import com.swntq.ledger.AccountType
import com.swntq.ledger.EntryRequest
import com.swntq.ledger.Leg
import com.swntq.ledger.LedgerService
import com.swntq.ledger.OwnerType
import com.swntq.ledger.PlatformAccounts
import com.swntq.ledger.Side
import com.swntq.ledger.StatementLine
import com.swntq.payments.LimitsProperties
import com.swntq.rails.OpenWalletRequest
import com.swntq.rails.RailClient
import com.swntq.rails.RailResult
import com.swntq.rails.TopUpMethod
import com.swntq.rails.TopUpRequest
import jakarta.servlet.http.HttpServletRequest
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.security.core.annotation.AuthenticationPrincipal
import org.springframework.security.oauth2.jwt.Jwt
import org.springframework.stereotype.Service
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import tools.jackson.databind.ObjectMapper
import java.util.UUID

data class WalletView(val balance: Long, val currency: String, val kycTier: Int, val limits: com.swntq.payments.TierLimits)
data class TopUpBody(val amount: Long, val method: TopUpMethod)
data class TopUpResult(val id: UUID, val status: String, val amount: Long, val balance: Long, val failureReason: String?)

@Service
class WalletService(
    private val jdbc: JdbcClient,
    private val ledger: LedgerService,
    private val users: UserRepository,
    private val rails: RailClient,
    private val limits: LimitsProperties,
    private val tx: TransactionTemplate,
) {
    fun view(userId: UUID): WalletView {
        val u = users.find(userId)!!
        return WalletView(ledger.balance(walletOf(userId)), "EGP", u.kycTier, limits.forTier(u.kycTier))
    }

    fun history(userId: UUID, limit: Int): List<StatementLine> = ledger.statement(walletOf(userId), limit.coerceIn(1, 100))

    /**
     * Adds money confirmed by Egypt Post. Flow: record PENDING -> ask Egypt Post -> credit wallet.
     * If Egypt Post does not answer, the top-up stays PENDING and is resolved by reconciliation, never guessed.
     */
    fun topUp(userId: UUID, idempotencyKey: String, body: TopUpBody): TopUpResult {
        if (body.amount <= 0) throw BadRequest("invalid_amount", "Amount must be positive")
        val user = users.find(userId)!!
        val wallet = walletOf(userId)
        val max = limits.forTier(user.kycTier).maxBalance
        if (ledger.balance(wallet) + body.amount > max) {
            throw Unprocessable("limit_balance", "Your wallet can hold up to EGP ${Money.toEgp(max)}")
        }

        val id = UUID.randomUUID()
        jdbc.sql(
            """INSERT INTO topup (id, user_id, amount, method, status, idempotency_key) VALUES (?, ?, ?, ?, 'PENDING', ?)
               ON CONFLICT (user_id, idempotency_key) DO NOTHING""",
        ).args(id, userId, body.amount, body.method.name, idempotencyKey).update()
        val (topupId, status) = jdbc.sql("SELECT id, status FROM topup WHERE user_id = ? AND idempotency_key = ?")
            .args(userId, idempotencyKey).query { rs, _ -> rs.getObject(1, UUID::class.java) to rs.getString(2) }.single()
        if (status != "PENDING") return result(topupId)

        val walletRef = user.externalWalletRef ?: when (val r = rails.openWallet(OpenWalletRequest("wallet:$userId", userId, user.phone, user.fullName))) {
            is RailResult.Success -> r.value.walletRef.also { users.setExternalWallet(userId, it) }
            else -> throw PartnerUnavailable("Egypt Post is not reachable. Try again shortly")
        }

        when (val r = rails.confirmTopUp(TopUpRequest("topup:$topupId", walletRef, body.amount, body.method))) {
            is RailResult.Success -> tx.executeWithoutResult {
                val entry = ledger.post(
                    EntryRequest(
                        "TOPUP", "topup:$topupId",
                        listOf(Leg(PlatformAccounts.FUNDING_FLOAT, Side.DEBIT, body.amount), Leg(wallet, Side.CREDIT, body.amount)),
                        reference = r.value.externalRef, description = "Top-up (${body.method})",
                    ),
                )
                jdbc.sql("UPDATE topup SET status = 'COMPLETED', external_ref = ?, journal_entry_id = ? WHERE id = ? AND status = 'PENDING'")
                    .args(r.value.externalRef, entry.id, topupId).update()
            }
            is RailResult.Declined -> jdbc.sql("UPDATE topup SET status = 'FAILED', failure_reason = ? WHERE id = ?")
                .args(r.reason.take(200), topupId).update()
            is RailResult.Unavailable -> Unit // stays PENDING; reconciliation settles it against Egypt Post's file
        }
        return result(topupId)
    }

    private fun result(id: UUID): TopUpResult =
        jdbc.sql("SELECT id, status, amount, user_id, failure_reason FROM topup WHERE id = ?").param(id).query { rs, _ ->
            TopUpResult(
                rs.getObject(1, UUID::class.java), rs.getString(2), rs.getLong(3),
                ledger.balance(walletOf(rs.getObject(4, UUID::class.java))), rs.getString(5),
            )
        }.single()

    private fun walletOf(userId: UUID) = ledger.accountId(OwnerType.CUSTOMER, userId, AccountType.WALLET)
        ?: ledger.ensureAccount(OwnerType.CUSTOMER, userId, AccountType.WALLET)
}

@RestController
@RequestMapping("/v1/wallet")
class WalletController(
    private val wallet: WalletService,
    private val signatures: DeviceSignatureVerifier,
    private val json: ObjectMapper,
) {
    @GetMapping
    fun view(@AuthenticationPrincipal jwt: Jwt) = wallet.view(jwt.caller().userId)

    @GetMapping("/transactions")
    fun history(@AuthenticationPrincipal jwt: Jwt, @RequestParam(defaultValue = "50") limit: Int) =
        wallet.history(jwt.caller().userId, limit)

    @PostMapping("/topups")
    fun topUp(
        @AuthenticationPrincipal jwt: Jwt,
        @RequestHeader("Idempotency-Key") key: String,
        @RequestHeader("X-Device-Signature", required = false) signature: String?,
        @RequestBody raw: String,
        request: HttpServletRequest,
    ): TopUpResult {
        val caller = jwt.caller()
        signatures.verify(caller, "POST", request.requestURI, key, raw.toByteArray(), signature)
        val body = try { json.readValue(raw, TopUpBody::class.java) } catch (e: Exception) {
            throw BadRequest("invalid_request", "Malformed top-up request")
        }
        return wallet.topUp(caller.userId, key, body)
    }
}
