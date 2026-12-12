package com.swntq

import com.swntq.settlement.SettlementService
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.core.env.Environment
import org.springframework.test.context.ActiveProfiles
import tools.jackson.databind.ObjectMapper
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** The whole MVP loop over real HTTP: sign up, top up through mock Egypt Post, scan, pay, settle, reconcile. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
@Import(CleanDatabase::class)
class PaymentFlowTest {
    @Autowired lateinit var env: Environment
    @Autowired lateinit var json: ObjectMapper
    @Autowired lateinit var settlement: SettlementService

    private fun device(role: String) = Device("http://localhost:" + env.getProperty("local.server.port"), json, role)

    private fun customer(topUp: Long): Device {
        val c = device("CUSTOMER")
        assertEquals(200, c.signIn().status)
        assertEquals(200, c.put("/v1/me", mapOf("fullName" to "Mona Customer")).status)
        assertEquals(200, c.put("/v1/auth/pin", mapOf("pin" to "482913")).status)
        if (topUp > 0) {
            val t = c.signedPost("/v1/wallet/topups", mapOf("amount" to topUp, "method" to "POST_OFFICE_CASH"))
            assertEquals("COMPLETED", t.body["status"], t.toString())
        }
        return c
    }

    private fun merchant(name: String): Device {
        val m = device("MERCHANT")
        assertEquals(200, m.signIn().status)
        val r = m.post("/v1/merchant", mapOf("name" to name, "category" to "RESTAURANT", "payoutIban" to "EG380019000500000000263180002"))
        assertEquals(200, r.status, r.toString())
        return m
    }

    @Test
    fun `customer pays merchant by dynamic QR, settles and reconciles`() {
        val c = customer(50_000) // EGP 500.00
        val m = merchant("Koshary El Tahrir")

        val intent = m.post("/v1/merchant/payment-intents", mapOf("amount" to 12_050, "note" to "Table 4"))
        assertEquals(200, intent.status, intent.toString())
        val qr = intent.body["qr"] as String

        val payee = c.post("/v1/qr/resolve", mapOf("qr" to qr))
        assertEquals("Koshary El Tahrir", payee.body["merchantName"])
        assertEquals(12_050L, payee.body["amount"].long())

        val key = UUID.randomUUID().toString()
        val body = mapOf("intentId" to payee.body["intentId"], "pin" to "482913")
        val paid = c.signedPost("/v1/payments", body, key)
        assertEquals(200, paid.status, paid.toString())
        assertEquals(37_950L, paid.body["balanceAfter"].long())
        assertEquals(181L, paid.body["fee"].long()) // 1.5% of 120.50 = 1.8075 -> 1.81

        // Retrying the same request returns the same payment and does not charge again.
        val again = c.signedPost("/v1/payments", body, key)
        assertEquals(paid.body["paymentId"], again.body["paymentId"])
        assertEquals(37_950L, c.get("/v1/wallet").body["balance"].long())

        // A paid request cannot be paid again with a new key.
        assertEquals(409, c.signedPost("/v1/payments", body).status)

        val dash = m.get("/v1/merchant")
        assertEquals(11_869L, dash.body["pendingBalance"].long())
        assertEquals(1, (dash.body["todayCount"] as Number).toInt())

        val today = LocalDate.now(ZoneId.of("Africa/Cairo"))
        val report = settlement.run(today)
        assertTrue(report.exceptions.isEmpty(), report.exceptions.toString())
        assertTrue(report.payoutsPaid >= 1)
        assertEquals(0L, m.get("/v1/merchant").body["availableBalance"].long())
        assertEquals(0L, m.get("/v1/merchant").body["pendingBalance"].long())

        // Running it again changes nothing.
        val rerun = settlement.run(today)
        assertEquals(0, rerun.paymentsSettled)
        assertTrue(rerun.exceptions.isEmpty(), rerun.exceptions.toString())
    }

    @Test
    fun `static QR payment with typed amount`() {
        val c = customer(10_000)
        val m = merchant("Bakery Zamalek")
        val code = (m.get("/v1/merchant").body["staticQr"] as String)
        val payee = c.post("/v1/qr/resolve", mapOf("qr" to code))
        val r = c.signedPost("/v1/payments", mapOf("merchantCode" to payee.body["merchantCode"], "amount" to 2_500, "pin" to "482913"))
        assertEquals(200, r.status, r.toString())
        assertEquals(7_500L, r.body["balanceAfter"].long())
    }

    @Test
    fun `security checks block bad requests`() {
        val c = customer(10_000)
        val m = merchant("Pharmacy Dokki")
        val intentId = m.post("/v1/merchant/payment-intents", mapOf("amount" to 1_000)).body["id"]

        // tampered body: signature no longer matches
        assertEquals(401, c.signedPost("/v1/payments", mapOf("intentId" to intentId, "pin" to "482913"), tamper = true).status)
        // wrong PIN
        val wrong = c.signedPost("/v1/payments", mapOf("intentId" to intentId, "pin" to "111112"))
        assertEquals(403, wrong.status); assertEquals("wrong_pin", (wrong.body["error"] as Map<*, *>)["code"])
        // more than the balance
        val big = m.post("/v1/merchant/payment-intents", mapOf("amount" to 20_000)).body["id"]
        assertEquals(422, c.signedPost("/v1/payments", mapOf("intentId" to big, "pin" to "482913")).status)
        // customers cannot call merchant APIs, and no token means no access
        assertEquals(403, c.post("/v1/merchant/payment-intents", mapOf("amount" to 1)).status)
        assertEquals(401, device("CUSTOMER").get("/v1/wallet").status)
        // the balance is untouched
        assertEquals(10_000L, c.get("/v1/wallet").body["balance"].long())
    }

    @Test
    fun `Egypt Post declines and timeouts are handled safely`() {
        val c = customer(0)
        val declined = c.signedPost("/v1/wallet/topups", mapOf("amount" to 1_313, "method" to "CARD"))
        assertEquals("FAILED", declined.body["status"])
        val hung = c.signedPost("/v1/wallet/topups", mapOf("amount" to 9_999, "method" to "CARD"))
        assertEquals("PENDING", hung.body["status"])
        assertEquals(0L, c.get("/v1/wallet").body["balance"].long())
        assertNotNull(c.get("/v1/wallet/transactions").list)
    }
}
