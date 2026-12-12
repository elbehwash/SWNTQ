package com.swntq.rails

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty
import org.springframework.stereotype.Component
import java.time.LocalDate

/**
 * Placeholder for the real Egypt Post integration. Egypt Post builds its side to SWNTQ's specification
 * (docs/egypt-post-api.md). Fill in transport, mutual TLS and message signing once their endpoint exists.
 * Selected with `swntq.rails.egypt-post.mode=live`.
 */
@Component
@ConditionalOnProperty(name = ["swntq.rails.egypt-post.mode"], havingValue = "live")
class LiveEgyptPostGateway(private val props: RailsProperties) : EgyptPostGateway {
    private fun notYet(): Nothing = throw UnsupportedOperationException("Egypt Post live API not integrated yet")

    override fun linkAccount(req: LinkAccountRequest): RailResult<AccountLink> = notYet()
    override fun mandateStatus(accountRef: String): RailResult<MandateStatus> = notYet()
    override fun balanceInquiry(accountRef: String, amount: Long): RailResult<Boolean> = notYet()
    override fun debitCustomer(req: DebitRequest): RailResult<DebitApproved> = notYet()
    override fun transferToAccount(req: TransferRequest): RailResult<TransferReceipt> = notYet()
    override fun swntqAccountBalance(): RailResult<Long> = notYet()
    override fun submitSettlementReport(date: LocalDate, csv: String): RailResult<String> = notYet()
    override fun fetchStatement(date: LocalDate): RailResult<EgyptPostStatement> = notYet()
    override fun health() = RailHealth(false, "live adapter not implemented; base URL ${props.egyptPost.baseUrl}")
}
