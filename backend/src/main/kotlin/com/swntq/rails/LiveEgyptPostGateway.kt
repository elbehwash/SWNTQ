package com.swntq.rails

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty
import org.springframework.stereotype.Component
import java.time.LocalDate

/**
 * Placeholder for the real Egypt Post integration. Fill in once Egypt Post shares its API specification:
 * transport (REST/SOAP/ISO 20022 files), mutual TLS certificates, message signing, and field mappings.
 * Selected with `swntq.rails.egypt-post.mode=live`. Must pass EgyptPostContractTest before going live.
 */
@Component
@ConditionalOnProperty(name = ["swntq.rails.egypt-post.mode"], havingValue = "live")
class LiveEgyptPostGateway(private val props: RailsProperties) : EgyptPostGateway {
    private fun notYet(): Nothing = throw UnsupportedOperationException("Egypt Post live API not integrated yet")

    override fun openWallet(req: OpenWalletRequest): RailResult<ExternalWalletRef> = notYet()
    override fun verifyKyc(req: KycRequest): RailResult<KycDecision> = notYet()
    override fun confirmTopUp(req: TopUpRequest): RailResult<TopUpConfirmation> = notYet()
    override fun requestPayout(req: PayoutRequest): RailResult<PayoutReceipt> = notYet()
    override fun fetchSettlementFile(date: LocalDate): RailResult<SettlementFile> = notYet()
    override fun health() = RailHealth(false, "live adapter not implemented; base URL ${props.egyptPost.baseUrl}")
}
