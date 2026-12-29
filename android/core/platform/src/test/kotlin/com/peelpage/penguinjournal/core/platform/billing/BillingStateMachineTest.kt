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
    private val winbackOffer = BillingClientWrapper.offers.first { it.productId == "peelpage.pro.annual.winback" }
    private val monthlyOffer = BillingClientWrapper.offers.first { it.productId == "peelpage.pro.monthly" }
    private val lifetimeOffer = BillingClientWrapper.offers.first { it.productId == "peelpage.pro.lifetime" }

    private data class GrantedEntitlement(
        val proSource: String,
        val expiresAtMillis: Long?,
        val productId: String
    )

    private class FakeEntitlementSink : BillingEntitlementSink {
        val grants = mutableListOf<GrantedEntitlement>()
        val tokens = mutableListOf<String>()
        val authoritativeSyncFlags = mutableListOf<Boolean>()
        val autoRenewFlags = mutableListOf<Boolean>()
        var revokeCount: Int = 0
        var verifyHandler: suspend (String, String) -> BillingEntitlementVerification = { _, _ ->
            BillingEntitlementVerification()
        }

        override suspend fun verifyStorePurchase(
            productId: String,
            purchaseToken: String
        ): BillingEntitlementVerification = verifyHandler(productId, purchaseToken)

        override suspend fun grantProEntitlement(
            proSource: String,
            expiresAtMillis: Long?,
            productId: String,
            purchaseToken: String,
            isAuthoritativeFullSync: Boolean,
            isAutoRenewing: Boolean,
            isRestore: Boolean
        ) {
            tokens += purchaseToken
            grants += GrantedEntitlement(proSource, expiresAtMillis, productId)
            authoritativeSyncFlags += isAuthoritativeFullSync
            autoRenewFlags += isAutoRenewing
        }

        override suspend fun revokeStoreProEntitlement() {
            revokeCount += 1
        }
    }

    private class FakeBillingGateway : BillingGateway {
        override var isConnected: Boolean = true
        val queriedProductTypes = mutableListOf<BillingProductType>()
        val queriedPurchaseTypes = mutableListOf<BillingProductType>()
        val acknowledgedTokens = mutableListOf<String>()

        var subProducts: List<BillingProductOffer> = listOf(
            BillingProductOffer("peelpage.pro.annual", BillingProductType.SUBS, "$29.99", "offer_annual"),
            BillingProductOffer(
                productId = "peelpage.pro.annual.winback",
                productType = BillingProductType.SUBS,
                formattedPrice = "$29.99",
                offerToken = "offer_winback",
                introFormattedPrice = "$19.99",
                introPriceAmountMicros = 19_990_000L
            ),
            BillingProductOffer("peelpage.pro.monthly", BillingProductType.SUBS, "$6.99", "offer_monthly"),
            BillingProductOffer("peelpage.pro.weekly", BillingProductType.SUBS, "$3.99", "offer_weekly")
        )
        var inAppProducts: List<BillingProductOffer> = listOf(
            BillingProductOffer("peelpage.pro.lifetime", BillingProductType.INAPP, "$99.99", null)
        )
        var subsQueryOk: Boolean = true
        var inAppQueryOk: Boolean = true
        var activeSubPurchases: List<BillingPurchaseRecord> = emptyList()
        var activeInAppPurchases: List<BillingPurchaseRecord> = emptyList()
        var acknowledgeResult: Boolean = true
        val capturedReplacements = mutableListOf<BillingSubscriptionReplacement?>()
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
            offerToken: String?,
            replacement: BillingSubscriptionReplacement?
        ): BillingResponseStatus {
            capturedReplacements += replacement
            return launchHandler(productId, productType, offerToken)
        }

        override suspend fun acknowledgePurchase(purchaseToken: String): Boolean {
            acknowledgedTokens += purchaseToken
            return acknowledgeResult
        }

        override suspend fun queryActivePurchases(
            productType: BillingProductType
        ): BillingPurchasesQueryResult {
            queriedPurchaseTypes += productType
            return when (productType) {
                BillingProductType.SUBS -> BillingPurchasesQueryResult(
                    ok = subsQueryOk,
                    purchases = if (subsQueryOk) activeSubPurchases else emptyList()
                )
                BillingProductType.INAPP -> BillingPurchasesQueryResult(
                    ok = inAppQueryOk,
                    purchases = if (inAppQueryOk) activeInAppPurchases else emptyList()
                )
            }
        }
    }

    private fun createMachine(
        gateway: FakeBillingGateway = FakeBillingGateway(),
        sink: FakeEntitlementSink = FakeEntitlementSink(),
        nowMillis: Long = fixedNow,
        purchaseTimeoutMillis: Long = BillingStateMachine.DEFAULT_PURCHASE_TIMEOUT_MS
    ): Triple<BillingStateMachine, FakeBillingGateway, FakeEntitlementSink> {
        val machine = BillingStateMachine(
            offers = BillingClientWrapper.offers,
            gateway = gateway,
            entitlementSink = sink,
            clockMillis = { nowMillis },
            purchaseTimeoutMillis = purchaseTimeoutMillis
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
            Triple(winbackOffer, "subscription", fixedNow + 365L * dayMillis),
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
                            isAcknowledged = false,
                            purchaseTimeMillis = fixedNow
                        )
                    )
                )
            )

            assertEquals(BillingPurchaseOutcome.PURCHASED, purchaseJob.await())
            assertEquals(listOf(token), gateway.acknowledgedTokens)
            assertEquals(listOf(token), sink.tokens)
            assertFalse(machine.hasPendingPurchase.value)
            assertEquals(
                listOf(GrantedEntitlement(expectedSource, expectedExpires, offer.productId)),
                sink.grants
            )
        }
    }

    @Test
    fun foreignAccountCannotReceiveOrAcknowledgePurchase() = runTest {
        val (machine, gateway, sink) = createMachine()
        val purchase = BillingPurchaseRecord(
            "foreign", listOf(lifetimeOffer.productId), BillingPurchaseState.PURCHASED,
            isAcknowledged = false, accountId = "other-account"
        )
        machine.onPurchasesUpdated(BillingPurchaseUpdate(BillingResponseStatus.OK, listOf(purchase)))
        assertTrue(gateway.acknowledgedTokens.isEmpty())
        assertTrue(sink.grants.isEmpty())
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
                isAcknowledged = false,
                purchaseTimeMillis = fixedNow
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

    @Test
    fun authoritativeEmptyRestoreRevokesStoreProWhileErrorsDisconnectedAndPendingNeverRevoke() = runTest {
        // 1. Authoritative empty SUBS + INAPP (both ok = true) invokes revokeStoreProEntitlement()
        val (machineEmpty, _, sinkEmpty) = createMachine()
        assertFalse(machineEmpty.restorePurchases())
        assertEquals(1, sinkEmpty.revokeCount)
        assertFalse(machineEmpty.hasPendingPurchase.value)

        // 2. SUBS query failure (ok = false) NEVER revokes
        val (machineSubErr, gatewaySubErr, sinkSubErr) = createMachine()
        gatewaySubErr.subsQueryOk = false
        assertFalse(machineSubErr.restorePurchases())
        assertEquals(0, sinkSubErr.revokeCount)

        // 3. INAPP query failure (ok = false) NEVER revokes
        val (machineInAppErr, gatewayInAppErr, sinkInAppErr) = createMachine()
        gatewayInAppErr.inAppQueryOk = false
        assertFalse(machineInAppErr.restorePurchases())
        assertEquals(0, sinkInAppErr.revokeCount)

        // 4. Disconnected NEVER revokes
        val (machineDisc, gatewayDisc, sinkDisc) = createMachine()
        gatewayDisc.isConnected = false
        assertFalse(machineDisc.restorePurchases())
        assertEquals(0, sinkDisc.revokeCount)

        // 5. PENDING purchase does NOT grant Pro and does NOT revoke
        val (machinePending, gatewayPending, sinkPending) = createMachine()
        gatewayPending.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_pending_no_revoke",
                productIds = listOf(annualOffer.productId),
                state = BillingPurchaseState.PENDING,
                isAcknowledged = false
            )
        )
        assertFalse(machinePending.restorePurchases())
        assertTrue(machinePending.hasPendingPurchase.value)
        assertTrue(sinkPending.grants.isEmpty())
        assertEquals(0, sinkPending.revokeCount)
    }

    @Test
    fun cancelledNonRenewingSubscriptionDoesNotSlideExpiryAndAutoRenewingUsesOfflineGrace() = runTest {
        val day0 = 1_700_000_000_000L
        val day364 = day0 + 364L * dayMillis
        val expectedDay365 = day0 + 365L * dayMillis

        // Cancelled non-renewing annual sub on Day 364 must expire at Day 365 (NOT Day 729!)
        val (machineCancelled, gatewayCancelled, sinkCancelled) = createMachine(nowMillis = day364)
        gatewayCancelled.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_cancelled_annual",
                productIds = listOf(annualOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true,
                purchaseTimeMillis = day0,
                isAutoRenewing = false
            )
        )
        assertTrue(machineCancelled.restorePurchases())
        assertEquals(
            listOf(GrantedEntitlement("subscription", expectedDay365, annualOffer.productId)),
            sinkCancelled.grants
        )

        // Renewed auto-renewing annual sub on Day 400 (original purchaseTime = Day 0) uses 7-day offline grace
        val day400 = day0 + 400L * dayMillis
        val expectedGrace = day400 + BillingStateMachine.RENEWAL_OFFLINE_GRACE_DAYS * dayMillis
        val (machineRenewed, gatewayRenewed, sinkRenewed) = createMachine(nowMillis = day400)
        gatewayRenewed.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_renewed_annual",
                productIds = listOf(annualOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true,
                purchaseTimeMillis = day0,
                isAutoRenewing = true
            )
        )
        assertTrue(machineRenewed.restorePurchases())
        assertEquals(
            listOf(GrantedEntitlement("subscription", expectedGrace, annualOffer.productId)),
            sinkRenewed.grants
        )
    }

    @Test
    fun coroutineCancellationMidPurchaseClearsPendingDeferredAndReleasesMutex() = runTest {
        val (machine, _, sink) = createMachine()

        val cancelledJob = async { machine.startPurchase(monthlyOffer, hasActivity = true) }
        testScheduler.runCurrent()
        assertTrue(machine.hasPendingDeferred)

        cancelledJob.cancel()
        testScheduler.runCurrent()
        assertFalse("Cancelled purchase must clear pendingPurchaseResult", machine.hasPendingDeferred)

        // Subsequent purchase acquires purchaseMutex cleanly and succeeds
        val nextJob = async { machine.startPurchase(lifetimeOffer, hasActivity = true) }
        testScheduler.runCurrent()
        machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_after_cancel",
                        productIds = listOf(lifetimeOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false
                    )
                )
            )
        )
        assertEquals(BillingPurchaseOutcome.PURCHASED, nextJob.await())
        assertFalse(machine.hasPendingDeferred)
        assertEquals(
            listOf(GrantedEntitlement("lifetime", null, lifetimeOffer.productId)),
            sink.grants
        )
    }

    @Test
    fun purchaseTimeoutReturnsUserCanceledClearsPendingDeferredAndReleasesMutex() = runTest {
        val (machine, _, sink) = createMachine(purchaseTimeoutMillis = 50L)

        val timedOutOutcome = machine.startPurchase(annualOffer, hasActivity = true)
        assertEquals(BillingPurchaseOutcome.USER_CANCELED, timedOutOutcome)
        assertEquals(BillingPurchaseOutcome.USER_CANCELED, machine.lastOutcome.value)
        assertFalse("Timed-out purchase must clear pendingPurchaseResult", machine.hasPendingDeferred)
        assertTrue(sink.grants.isEmpty())

        // Subsequent purchase succeeds cleanly after timeout released purchaseMutex
        val nextJob = async { machine.startPurchase(monthlyOffer, hasActivity = true) }
        testScheduler.runCurrent()
        machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_after_timeout",
                        productIds = listOf(monthlyOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = true
                    )
                )
            )
        )
        assertEquals(BillingPurchaseOutcome.PURCHASED, nextJob.await())
        assertEquals(1, sink.grants.size)
        assertEquals(listOf(false), sink.authoritativeSyncFlags)
    }

    @Test
    fun cancelledRenewedAndPostTrialSubscriptionsRemainActiveWithinCurrentCycleAndGrace() = runTest {
        val day0 = fixedNow

        // Renewed monthly sub (Cycle 2: Day 30..60), cancelled on Day 35 -> Day 42 (bounded 7-day grace, > now)
        val day35 = day0 + 35L * dayMillis
        val expectedDay42 = day35 + BillingStateMachine.RENEWAL_OFFLINE_GRACE_DAYS * dayMillis
        val (machineMonth2, gwMonth2, sinkMonth2) = createMachine(nowMillis = day35)
        gwMonth2.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_m2_cancel",
                productIds = listOf(monthlyOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true,
                purchaseTimeMillis = day0,
                isAutoRenewing = false
            )
        )
        assertTrue(machineMonth2.restorePurchases())
        assertEquals(
            listOf(GrantedEntitlement("subscription", expectedDay42, monthlyOffer.productId)),
            sinkMonth2.grants
        )
        assertEquals(listOf(true), sinkMonth2.authoritativeSyncFlags)

        // Renewed monthly sub on Day 59 (1 day before Cycle 2 end Day 60) -> exact Day 60 (non-sliding past cycle end)
        val day59 = day0 + 59L * dayMillis
        val expectedDay60 = day0 + 60L * dayMillis
        val (machineMonth2End, gwMonth2End, sinkMonth2End) = createMachine(nowMillis = day59)
        gwMonth2End.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_m2_end",
                productIds = listOf(monthlyOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true,
                purchaseTimeMillis = day0,
                isAutoRenewing = false
            )
        )
        assertTrue(machineMonth2End.restorePurchases())
        assertEquals(
            listOf(GrantedEntitlement("subscription", expectedDay60, monthlyOffer.productId)),
            sinkMonth2End.grants
        )

        // Renewed annual sub on Day 400 (original purchaseTime = Day 0, cancelled) -> Day 407 (> now, 7d grace)
        val day400 = day0 + 400L * dayMillis
        val expectedDay407 = day400 + BillingStateMachine.RENEWAL_OFFLINE_GRACE_DAYS * dayMillis
        val (machineYear2, gwYear2, sinkYear2) = createMachine(nowMillis = day400)
        gwYear2.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_y2_cancel",
                productIds = listOf(annualOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true,
                purchaseTimeMillis = day0,
                isAutoRenewing = false
            )
        )
        assertTrue(machineYear2.restorePurchases())
        assertEquals(
            listOf(GrantedEntitlement("subscription", expectedDay407, annualOffer.productId)),
            sinkYear2.grants
        )

        // Missing purchaseTimeMillis (0L) caps to 7-day offline grace instead of sliding a full 365 days
        val (machineMissingTime, gwMissingTime, sinkMissingTime) = createMachine(nowMillis = day0)
        gwMissingTime.activeSubPurchases = listOf(
            BillingPurchaseRecord(
                purchaseToken = "tok_zero_time",
                productIds = listOf(annualOffer.productId),
                state = BillingPurchaseState.PURCHASED,
                isAcknowledged = true,
                purchaseTimeMillis = 0L,
                isAutoRenewing = false
            )
        )
        assertTrue(machineMissingTime.restorePurchases())
        assertEquals(
            listOf(
                GrantedEntitlement(
                    "subscription",
                    day0 + BillingStateMachine.RENEWAL_OFFLINE_GRACE_DAYS * dayMillis,
                    annualOffer.productId
                )
            ),
            sinkMissingTime.grants
        )

        // Partial restore (inApp query failed) marks isAuthoritativeFullSync = false
        val (machinePartial, gwPartial, sinkPartial) = createMachine(nowMillis = day35)
        gwPartial.inAppQueryOk = false
        gwPartial.activeSubPurchases = gwMonth2.activeSubPurchases
        assertTrue(machinePartial.restorePurchases())
        assertEquals(listOf(false), sinkPartial.authoritativeSyncFlags)
    }

    @Test
    fun serverVerificationFailureAndConflictBlockAcknowledgeAndLocalGrant() = runTest {
        val (machineConflict, gwConflict, sinkConflict) = createMachine()
        sinkConflict.verifyHandler = { _, _ ->
            BillingEntitlementVerification(status = BillingEntitlementVerifyStatus.ACCOUNT_CONFLICT)
        }
        val conflictOutcome = machineConflict.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_conflict",
                        productIds = listOf(annualOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false,
                        purchaseTimeMillis = fixedNow
                    )
                )
            )
        )
        assertEquals(BillingPurchaseOutcome.ACCOUNT_CONFLICT, conflictOutcome)
        assertTrue(gwConflict.acknowledgedTokens.isEmpty())
        assertTrue(sinkConflict.grants.isEmpty())

        val (machineRetry, gwRetry, sinkRetry) = createMachine()
        sinkRetry.verifyHandler = { _, _ ->
            BillingEntitlementVerification(status = BillingEntitlementVerifyStatus.RETRYABLE_ERROR)
        }
        val retryOutcome = machineRetry.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_retry",
                        productIds = listOf(monthlyOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false,
                        purchaseTimeMillis = fixedNow
                    )
                )
            )
        )
        assertEquals(BillingPurchaseOutcome.VERIFICATION_FAILED, retryOutcome)
        assertTrue(gwRetry.acknowledgedTokens.isEmpty())
        assertTrue(sinkRetry.grants.isEmpty())
    }

    @Test
    fun serverAcknowledgedVerificationSkipsClientAckUsesAuthoritativeExpiryAndEnablesPlanReplacement() = runTest {
        val serverTrialExpiry = fixedNow + 7L * dayMillis
        val (machine, gateway, sink) = createMachine()
        sink.verifyHandler = { _, _ ->
            BillingEntitlementVerification(
                status = BillingEntitlementVerifyStatus.VERIFIED,
                serverAcknowledged = true,
                verifiedExpiresAtMillis = serverTrialExpiry,
                isActive = true
            )
        }

        val outcome = machine.onPurchasesUpdated(
            BillingPurchaseUpdate(
                status = BillingResponseStatus.OK,
                purchases = listOf(
                    BillingPurchaseRecord(
                        purchaseToken = "tok_monthly_active",
                        productIds = listOf(monthlyOffer.productId),
                        state = BillingPurchaseState.PURCHASED,
                        isAcknowledged = false,
                        purchaseTimeMillis = fixedNow,
                        isAutoRenewing = true
                    )
                )
            )
        )
        assertEquals(BillingPurchaseOutcome.PURCHASED, outcome)
        assertTrue("Server already acknowledged, client must skip duplicate ack", gateway.acknowledgedTokens.isEmpty())
        assertEquals(listOf(GrantedEntitlement("subscription", serverTrialExpiry, monthlyOffer.productId)), sink.grants)
        assertEquals(listOf(true), sink.autoRenewFlags)
        assertEquals(monthlyOffer.productId, machine.activeProductId.value)
        assertTrue(machine.isActiveAutoRenewing.value)

        // Switching from active monthly plan to annual plan forwards oldPurchaseToken replacement params
        gateway.launchHandler = { _, _, _ -> BillingResponseStatus.USER_CANCELED }
        machine.startPurchase(annualOffer, hasActivity = true, replacementMode = 2)
        val replacement = gateway.capturedReplacements.last()
        assertEquals("tok_monthly_active", replacement?.oldPurchaseToken)
        assertEquals(2, replacement?.replacementMode)
    }

    @Test
    fun restorePurchasesWithStatusDistinguishesNoPurchasesAndHelperCalculations() = runTest {
        val (machine, _, _) = createMachine()
        assertEquals(BillingRestoreStatus.NO_ACTIVE_PURCHASES, machine.restorePurchasesWithStatus())

        assertEquals(7, BillingClientWrapper.parseIsoPeriodToDays("P7D"))
        assertEquals(7, BillingClientWrapper.parseIsoPeriodToDays("P1W"))
        assertEquals(30, BillingClientWrapper.parseIsoPeriodToDays("P1M"))
        assertEquals(365, BillingClientWrapper.parseIsoPeriodToDays("P1Y"))
        assertEquals(null, BillingClientWrapper.parseIsoPeriodToDays("invalid"))

        assertEquals(50, BillingClientWrapper.computeSavingsPercent(4_990_000L, 29_940_000L))
        assertEquals(null, BillingClientWrapper.computeSavingsPercent(0L, 29_990_000L))

        val (machineDiscState, _, _) = createMachine()
        machineDiscState.onDisconnected()
        assertEquals(BillingCatalogState.UNAVAILABLE, machineDiscState.catalogState.value)

        assertEquals(
            "https://play.google.com/store/account/subscriptions?sku=peelpage.pro.annual&package=com.peelpage.penguinjournal",
            BillingClientWrapper.manageSubscriptionsUrl("peelpage.pro.annual")
        )
        assertEquals(
            "https://play.google.com/store/account/subscriptions?package=com.peelpage.penguinjournal",
            BillingClientWrapper.manageSubscriptionsUrl("peelpage.pro.lifetime")
        )
    }
}
