package com.swntq.rails

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("swntq.rails")
data class RailsProperties(val egyptPost: EgyptPost = EgyptPost()) {
    data class EgyptPost(
        val mode: String = "mock",
        val baseUrl: String = "",
        val timeoutMs: Long = 3000,
        val mockLatencyMs: Long = 50,
        /** Egypt Post's share of collected fees, in basis points (5000 = 50%). Placeholder until terms are signed. */
        val feeShareBps: Int = 5000,
        val breakerFailureThreshold: Int = 5,
        val breakerOpenMs: Long = 30_000,
    )
}
