package com.peelpage.penguinjournal.core.platform.billing

import kotlinx.coroutines.async
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BillingStateMachineTest {
    private val fixedNow = 1_700_000_000_000L
    private val dayMillis = 86_400_000L

    private val annualOffer = BillingClientWrapper.offers.first { it.productId == "peelpage.pro.annual" }
    private val monthlyOffer = BillingClientWrapper.offers.first { it.productId == "peelpage.pro.monthly" }
    private val lifetimeOffer = BillingClientWrapper.offers.first { it.productId == "peelpage.pro.lifetime" }

    private data class GrantedEntitlement(
        val proSource: String,
        val expiresAtMillis: Long?,
        val productId: String
    )

    private class FakeEntitlementSink : BillingEntitlementSink {
        val grants = mutableListOf<GrantedEntitlement>()

        override suspend fun grantProEntitlement(
            proSource: String,
            expiresAtMillis: Long?,
            productId: String
        ) {
            grants += GrantedEntitlement(proSource, expiresAtMillis, productId)
        }
    }

    private class FakeBillingGateway : BillingGateway {
        override var isConnected: Boolean = true
        val queriedProductTypes = mutableListOf<BillingProductType>()
        val queriedPurchaseTypes = mutableListOf<BillingProductType>()
        val acknowledgedTokens = mutableListOf<String>()

        var subProducts: List<BillingProductOffer> = listOf(
            BillingProductOffer("peelpage.pro.annual", BillingProductType.SUBS, "$29.99", "offer_annual"),
            BillingProductOffer("peelpage.pro.monthly", BillingProductType.SUBS, "$4.99", "offer_monthly"),
            BillingProductOffer("peelpage.pro.weekly", BillingProductType.SUBS, "$1.99", "offer_weekly")
        )
        var inAppProducts: List<BillingProductOffer> = listOf(
            BillingProductOffer("peelpage.pro.lifetime", BillingProductType.INAPP, "$79.99", null)
        )
        var activeSubPurchases: List<BillingPurchaseRecord> = emptyList()
        var activeInAppPurchases: List<BillingPurchaseRecord> = emptyList()
        var acknowledgeResult: Boolean = true
        var launchHandler: suspend (String, BillingProductType, String?) -> BillingResponseStatus = { _, _, _ ->
            BillingResponseStatus.OK
        }

        override suspend fun queryProducts(
            productType: BillingProductType,
            productIds: List<String>
        ): List<BillingProductOffer> {
            queriedProductTypes += productType
            return when (productType) {
                BillingProductType.SUBS -> subProducts.filter { it.productId in productIds }
                BillingProductType.INAPP -> inAppProducts.filter { it.productId in productIds }
            }
        }

        override suspend fun launchPurchaseFlow(
            productId: String,
            productType: BillingProductType,
            offerToken: String?
        ): BillingResponseStatus = launchHandler(productId, productType, offerToken)

        override suspend fun acknowledgePurchase(purchaseToken: String): Boolean {
            acknowledgedTokens += purchaseToken
            return acknowledgeResult
        }

        override suspend fun queryActivePurchases(
            productType: BillingProductType
        ): List<BillingPurchaseRecord> {
            queriedPurchaseTypes += productType
            return when (productType) {
                BillingProductType.SUBS -> activeSubPurchases
                BillingProductType.INAPP -> activeInAppPurchases
            }
        }
    }

    private fun createMachine(
        gateway: FakeBillingGateway = FakeBillingGateway(),
        sink: FakeEntitlementSink = FakeEntitlementSink()
    ): Triple<BillingStateMachine, FakeBillingGateway, FakeEntitlementSink> {
        val machine = BillingStateMachine(
            offers = BillingClientWrapper.offers,
            gateway = gateway,
            entitlementSink = sink,
            clockMillis = { fixedNow }
        )
        return Triple(machine, gateway, sink)
    }

    @Test
    fun disconnectedClientReturnsUnavailableAndNeverGrantsPro() = runTest {
        val (machine, gateway, sink) = createMachine()
        gateway.isConnected = false

        val outcome = machine.startPurchase(monthlyOffer, hasActivity = true)
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, outcome)
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, machine.lastOutcome.value)
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun nullActivityReturnsUnavailableAndNeverGrantsPro() = runTest {
        val (machine, _, sink) = createMachine()

        val outcome = machine.startPurchase(annualOffer, hasActivity = false)
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, outcome)
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun unloadedUnknownOrMissingOfferTokenNeverGrantsPro() = runTest {
        val (machine, gateway, sink) = createMachine()

        // Unknown SKU not in configured offers
        val unknownOffer = monthlyOffer.copy(productId = "peelpage.pro.unknown")
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, machine.startPurchase(unknownOffer, hasActivity = true))
        assertTrue(sink.grants.isEmpty())

        // Known SKU absent from Play queryProducts response
        gateway.subProducts = emptyList()
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, machine.startPurchase(monthlyOffer, hasActivity = true))
        assertTrue(sink.grants.isEmpty())

        // SUBS product returned without a valid offerToken
        gateway.subProducts = listOf(
            BillingProductOffer("peelpage.pro.monthly", BillingProductType.SUBS, "$4.99", offerToken = "  ")
        )
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, machine.startPurchase(monthlyOffer, hasActivity = true))
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun pendingPurchaseReturnsPendingDoesNotAcknowledgeAndNeverGrantsPro() = runTest {
        val (machine, gateway, sink) = createMachine()
        gateway.launchHandler = { _, _, _ -> BillingResponseStatus.OK }

        val purchaseJob = async { machine.startPurchase(monthlyOffer, hasActivity = true) }
        testScheduler.runCurrent()

        val updateOutcome = machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_pending_1",
                        productIds = listOf(monthlyOffer.productId),
                        state = BillingPurchaseState.PENDING,
                        isAcknowledged = false
                    )
                )
            )
        )

        assertEquals(BillingPurchaseOutcome.PENDING, updateOutcome)
        assertEquals(BillingPurchaseOutcome.PENDING, purchaseJob.await())
        assertTrue(machine.hasPendingPurchase.value)
        assertTrue(gateway.acknowledgedTokens.isEmpty())
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun userCanceledAndBillingErrorsNeverGrantPro() = runTest {
        val (machine, gateway, sink) = createMachine()

        gateway.launchHandler = { _, _, _ -> BillingResponseStatus.USER_CANCELED }
        assertEquals(BillingPurchaseOutcome.USER_CANCELED, machine.startPurchase(monthlyOffer, hasActivity = true))

        gateway.launchHandler = { _, _, _ -> BillingResponseStatus.SERVICE_UNAVAILABLE }
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, machine.startPurchase(monthlyOffer, hasActivity = true))

        gateway.launchHandler = { _, _, _ -> BillingResponseStatus.DEVELOPER_ERROR }
        assertEquals(BillingPurchaseOutcome.ERROR, machine.startPurchase(monthlyOffer, hasActivity = true))

        gateway.launchHandler = { _, _, _ -> BillingResponseStatus.ERROR }
        assertEquals(BillingPurchaseOutcome.ERROR, machine.startPurchase(monthlyOffer, hasActivity = true))

        assertEquals(
            BillingPurchaseOutcome.USER_CANCELED,
            machine.onPurchasesUpdated(BillingPurchaseUpdate(BillingResponseStatus.USER_CANCELED, emptyList()))
        )
        assertEquals(
            BillingPurchaseOutcome.ERROR,
            machine.onPurchasesUpdated(BillingPurchaseUpdate(BillingResponseStatus.ERROR, emptyList()))
        )
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun purchasedUnacknowledgedAcknowledgesAndGrantsExactEntitlementForMonthlyAnnualAndLifetime() = runTest {
        val cases = listOf(
            Triple(monthlyOffer, "subscription", fixedNow + 30L * dayMillis),
            Triple(annualOffer, "subscription", fixedNow + 365L * dayMillis),
            Triple(lifetimeOffer, "lifetime", null)
        )

        for ((offer, expectedSource, expectedExpires) in cases) {
            val (machine, gateway, sink) = createMachine()
            val token = "tok_${offer.productId}"

            val purchaseJob = async { machine.startPurchase(offer, hasActivity = true) }
            testScheduler.runCurrent()

            machine.onPurchasesUpdated(
                BillingPurchaseUpdate(
                    status = BillingResponseStatus.OK,
                    purchases = listOf(
                        BillingPurchaseRecord(
                            purchaseToken = token,
                            productIds = listOf(offer.productId),
                            state = BillingPurchaseState.PURCHASED,
                            isAcknowledged = false
                        )
                    )
                )
            )

            assertEquals(BillingPurchaseOutcome.PURCHASED, purchaseJob.await())
            assertEquals(listOf(token), gateway.acknowledgedTokens)
            assertFalse(machine.hasPendingPurchase.value)
            assertEquals(
                listOf(GrantedEntitlement(expectedSource, expectedExpires, offer.productId)),
                sink.grants
            )
        }
    }

    @Test
    fun purchasedUnacknowledgedWithAcknowledgeFailureDoesNotGrantPro() = runTest {
        val (machine, gateway, sink) = createMachine()
        gateway.acknowledgeResult = false

        val outcome = machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_ack_fail",
                        productIds = listOf(annualOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false
                    )
                )
            )
        )

        assertEquals(BillingPurchaseOutcome.ERROR, outcome)
        assertEquals(listOf("tok_ack_fail"), gateway.acknowledgedTokens)
        assertTrue(sink.grants.isEmpty())

        // Blank purchase token on unacknowledged purchase also refuses to grant Pro
        gateway.acknowledgeResult = true
        val blankOutcome = machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "  ",
                        productIds = listOf(annualOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false
                    )
                )
            )
        )
        assertEquals(BillingPurchaseOutcome.ERROR, blankOutcome)
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun purchasedAlreadyAcknowledgedGrantsProWithoutRedundantAcknowledge() = runTest {
        val (machine, gateway, sink) = createMachine()

        val outcome = machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_already_ack",
                        productIds = listOf(lifetimeOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = true
                    )
                )
            )
        )

        assertEquals(BillingPurchaseOutcome.PURCHASED, outcome)
        assertTrue(gateway.acknowledgedTokens.isEmpty())
        assertEquals(
            listOf(GrantedEntitlement("lifetime", null, lifetimeOffer.productId)),
            sink.grants
        )
    }

    @Test
    fun unknownSkuInPurchaseListIsIgnoredAndNeverGrantsPro() = runTest {
        val (machine, gateway, sink) = createMachine()

        val outcome = machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_foreign",
                        productIds = listOf("com.other.app.pro"),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false
                    )
                )
            )
        )

        assertEquals(BillingPurchaseOutcome.ERROR, outcome)
        assertTrue(gateway.acknowledgedTokens.isEmpty())
        assertTrue(sink.grants.isEmpty())
    }

    @Test
    fun itemAlreadyOwnedTriggersRestoreAndGrantsProOnlyWhenPlayReturnsActivePurchase() = runTest {
        // Case 1: ITEM_ALREADY_OWNED but Play returns no active purchase -> ERROR, no Pro granted
        val (machineEmpty, gatewayEmpty, sinkEmpty) = createMachine()
        gatewayEmpty.launchHandler = { _, _, _ -> BillingResponseStatus.ITEM_ALREADY_OWNED }
        gatewayEmpty.activeSubPurchases = emptyList()
        gatewayEmpty.activeInAppPurchases = emptyList()

        assertEquals(BillingPurchaseOutcome.ERROR, machineEmpty.startPurchase(annualOffer, hasActivity = true))
        assertTrue(sinkEmpty.grants.isEmpty())

        // Case 2: ITEM_ALREADY_OWNED and Play confirms active PURCHASED subscription -> ALREADY_OWNED + Pro granted
        val (machineOwned, gatewayOwned, sinkOwned) = createMachine()
        gatewayOwned.launchHandler = { _, _, _ -> BillingResponseStatus.ITEM_ALREADY_OWNED }
        gatewayOwned.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_existing_annual",
                productIds = listOf(annualOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = false
            )
        )

        assertEquals(BillingPurchaseOutcome.ALREADY_OWNED, machineOwned.startPurchase(annualOffer, hasActivity = true))
        assertEquals(listOf("tok_existing_annual"), gatewayOwned.acknowledgedTokens)
        assertEquals(
            listOf(GrantedEntitlement("subscription", fixedNow + 365L * dayMillis, annualOffer.productId)),
            sinkOwned.grants
        )
    }

    @Test
    fun restorePurchasesQueriesBothSubsAndInappAndHandlesEmptyPendingAndVerified() = runTest {
        // Disconnected returns false without querying
        val (machineDisc, gatewayDisc, sinkDisc) = createMachine()
        gatewayDisc.isConnected = false
        assertFalse(machineDisc.restorePurchases())
        assertTrue(gatewayDisc.queriedPurchaseTypes.isEmpty())
        assertTrue(sinkDisc.grants.isEmpty())

        // Empty queries both SUBS and INAPP, returns false, no Pro
        val (machineEmpty, gatewayEmpty, sinkEmpty) = createMachine()
        assertFalse(machineEmpty.restorePurchases())
        assertEquals(listOf(BillingProductType.SUBS, BillingProductType.INAPP), gatewayEmpty.queriedPurchaseTypes)
        assertTrue(sinkEmpty.grants.isEmpty())

        // Pending-only purchase returns false, does not acknowledge, does not grant Pro
        val (machinePending, gatewayPending, sinkPending) = createMachine()
        gatewayPending.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_pending_restore",
                productIds = listOf(monthlyOffer.productId),
                state = BillingPurchaseState.PENDING,
                isAcknowledged = false
            )
        )
        assertFalse(machinePending.restorePurchases())
        assertTrue(machinePending.hasPendingPurchase.value)
        assertTrue(gatewayPending.acknowledgedTokens.isEmpty())
        assertTrue(sinkPending.grants.isEmpty())

        // Verified purchases across SUBS + INAPP acknowledge unacknowledged and grant strongest (lifetime)
        val (machineValid, gatewayValid, sinkValid) = createMachine()
        gatewayValid.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_sub_monthly",
                productIds = listOf(monthlyOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true
            )
        )
        gatewayValid.activeInAppPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_inapp_lifetime",
                productIds = listOf(lifetimeOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = false
            )
        )
        assertTrue(machineValid.restorePurchases())
        assertEquals(listOf(BillingProductType.SUBS, BillingProductType.INAPP), gatewayValid.queriedPurchaseTypes)
        assertEquals(listOf("tok_inapp_lifetime"), gatewayValid.acknowledgedTokens)
        assertEquals(
            listOf(GrantedEntitlement("lifetime", null, lifetimeOffer.productId)),
            sinkValid.grants
        )
    }

    @Test
    fun refreshProductsUpdatesLocalizedPricesAndDisconnectCancelsPendingPurchase() = runTest {
        val (machine, gateway, sink) = createMachine()
        gateway.subProducts = listOf(
            BillingProductOffer("peelpage.pro.annual", BillingProductType.SUBS, "¥4,500", "tok_a"),
            BillingProductOffer("peelpage.pro.monthly", BillingProductType.SUBS, "¥750", "tok_m"),
            BillingProductOffer("peelpage.pro.weekly", BillingProductType.SUBS, "   ", "tok_w")
        )
        gateway.inAppProducts = listOf(
            BillingProductOffer("peelpage.pro.lifetime", BillingProductType.INAPP, "¥12,000", null)
        )

        val prices = machine.refreshProducts()
        assertEquals("¥4,500", prices["peelpage.pro.annual"])
        assertEquals("¥750", prices["peelpage.pro.monthly"])
        assertEquals("¥12,000", prices["peelpage.pro.lifetime"])
        assertFalse(prices.containsKey("peelpage.pro.weekly"))
        assertEquals(prices, machine.localizedPrices.value)

        // Disconnect while purchase is awaiting Play callback completes with UNAVAILABLE and never grants Pro
        val purchaseJob = async { machine.startPurchase(annualOffer, hasActivity = true) }
        testScheduler.runCurrent()
        machine.onDisconnected()
        assertEquals(BillingPurchaseOutcome.UNAVAILABLE, purchaseJob.await())
        assertTrue(sink.grants.isEmpty())
    }
}
