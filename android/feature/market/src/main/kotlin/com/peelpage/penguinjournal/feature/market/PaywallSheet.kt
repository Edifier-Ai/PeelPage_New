package com.peelpage.penguinjournal.feature.market

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WaxSealBadge
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigPropOverride
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.pricing.PaywallPricingPolicy
import com.peelpage.penguinjournal.core.domain.pricing.ProExpiryAlertKind
import com.peelpage.penguinjournal.core.domain.pricing.ProMembershipStatus
import com.peelpage.penguinjournal.core.domain.pricing.ProPlanTier
import java.text.NumberFormat
import java.util.Currency
import java.util.Locale
import com.peelpage.penguinjournal.core.platform.ads.TopOnAdConfig
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsParamKey
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.billing.BillingCatalogState
import com.peelpage.penguinjournal.core.platform.billing.BillingClientWrapper
import com.peelpage.penguinjournal.core.platform.billing.BillingProductOffer
import com.peelpage.penguinjournal.core.platform.billing.BillingPurchaseOutcome
import com.peelpage.penguinjournal.core.platform.billing.BillingRestoreStatus
import com.peelpage.penguinjournal.core.platform.billing.ProSkuOffer
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.sin

private const val ANNUAL_PRODUCT_ID = "peelpage.pro.annual"
private const val ANNUAL_WINBACK_PRODUCT_ID = BillingClientWrapper.ANNUAL_WINBACK_PRODUCT_ID
private const val WEEKLY_PRODUCT_ID = "peelpage.pro.weekly"
private const val MONTHLY_PRODUCT_ID = "peelpage.pro.monthly"
private const val LIFETIME_PRODUCT_ID = "peelpage.pro.lifetime"
private const val PLAY_TERMS_URL = "https://play.google.com/about/play-terms/"

private enum class PaywallLegalTopic {
    PRIVACY,
    TERMS
}

private data class PaywallPerkItem(
    val id: String,
    val assetKey: String,
    val labelKey: String
)

private val paywallPerks = listOf(
    PaywallPerkItem("sync", UIStickerAsset.BADGE_PRO_CROWN.key, "android.paywallv2.perk.sync"),
    PaywallPerkItem("shop", UIStickerAsset.BADGE_FISH_COIN.key, "paywallv2.perk.shop"),
    PaywallPerkItem("cottage", UIStickerAsset.NAV_PENGUIN_ROOM.key, "paywallv2.perk.cottage"),
    PaywallPerkItem("adventures", "stk_ui_world_map", "paywallv2.perk.adventures"),
    PaywallPerkItem("freeze", "stk_item_streak_freeze", "paywallv2.perk.freeze"),
    PaywallPerkItem("stickers", "stk_mood_star", "paywallv2.perk.stickers")
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PaywallSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    billingWrapper: BillingClientWrapper,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    initialWinback: Boolean = false,
    showWeeklyOption: Boolean = false,
    showLifetimeOption: Boolean = true
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val quietMode = appState.penguinState.quietMode
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val allowMotion = PeelMotion.allowsAmbientMotion(reduceMotion, quietMode)
    val analytics = remember(context) { AnalyticsService(context) }
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    val defaultSelectedId = remember(appState.paywallConfig.highlightPlan, showWeeklyOption, showLifetimeOption) {
        when (appState.paywallConfig.highlightPlan.trim().lowercase()) {
            "weekly" -> if (showWeeklyOption) WEEKLY_PRODUCT_ID else ANNUAL_PRODUCT_ID
            "monthly" -> MONTHLY_PRODUCT_ID
            "lifetime" -> if (showLifetimeOption) LIFETIME_PRODUCT_ID else ANNUAL_PRODUCT_ID
            else -> ANNUAL_PRODUCT_ID
        }
    }
    var selectedOfferId by remember(defaultSelectedId) { mutableStateOf(defaultSelectedId) }
    var isPurchasing by remember { mutableStateOf(false) }
    var isRestoring by remember { mutableStateOf(false) }
    var activeLegalTopic by remember { mutableStateOf<PaywallLegalTopic?>(null) }
    var showingWinback by remember { mutableStateOf(initialWinback && !appState.isPro) }
    var hasTriggeredWinbackInSession by remember { mutableStateOf(initialWinback && !appState.isPro) }
    var didPurchaseInSession by remember { mutableStateOf(false) }

    val localizedPrices by billingWrapper.localizedPrices.collectAsState()
    val productOffers by billingWrapper.productOffers.collectAsState()
    val catalogState by billingWrapper.catalogState.collectAsState()
    val hasPendingPurchase by billingWrapper.hasPendingPurchase.collectAsState()
    val activePlayProductId by billingWrapper.activeProductId.collectAsState()
    val uriHandler = LocalUriHandler.current

    val membership = appState.proMembership
    val currentActiveProductId = activePlayProductId ?: membership.productId
    val offers = BillingClientWrapper.offers
    val annualOffer = remember(offers) { offers.first { it.productId == ANNUAL_PRODUCT_ID } }
    val winbackOffer = remember(offers) { offers.first { it.productId == ANNUAL_WINBACK_PRODUCT_ID } }
    val weeklyOffer = remember(offers) { offers.first { it.productId == WEEKLY_PRODUCT_ID } }
    val monthlyOffer = remember(offers) { offers.first { it.productId == MONTHLY_PRODUCT_ID } }
    val lifetimeOffer = remember(offers) { offers.first { it.productId == LIFETIME_PRODUCT_ID } }
    val selectedOffer = offers.firstOrNull { it.productId == selectedOfferId } ?: annualOffer

    val annualPlayOffer = productOffers[ANNUAL_PRODUCT_ID]
    val winbackPlayOffer = productOffers[ANNUAL_WINBACK_PRODUCT_ID]
    val monthlyPlayOffer = productOffers[MONTHLY_PRODUCT_ID]
    val selectedPlayOffer = productOffers[selectedOffer.productId]
    val annualSavingsPercent = remember(monthlyPlayOffer, annualPlayOffer) {
        if (monthlyPlayOffer != null && annualPlayOffer != null &&
            monthlyPlayOffer.priceAmountMicros > 0L && annualPlayOffer.priceAmountMicros > 0L
        ) {
            BillingClientWrapper.computeSavingsPercent(
                monthlyPriceMicros = monthlyPlayOffer.priceAmountMicros,
                annualPriceMicros = annualPlayOffer.priceAmountMicros
            )
        } else {
            null
        }
    }
    val shouldDisplayWeekly = showWeeklyOption || currentActiveProductId == WEEKLY_PRODUCT_ID
    val shouldDisplayLifetime = showLifetimeOption || membership.isLifetime
    val winbackIntroMicros = winbackPlayOffer?.introPriceAmountMicros
    val isWinbackOfferVerified = winbackPlayOffer != null &&
        winbackIntroMicros != null &&
        winbackIntroMicros > 0L &&
        winbackPlayOffer.priceAmountMicros > winbackIntroMicros
    val winbackPresentation = remember(winbackPlayOffer, annualPlayOffer, localizedPrices, lang) {
        buildWinbackPresentation(
            winbackPlayOffer = winbackPlayOffer,
            annualPlayOffer = annualPlayOffer,
            localizedPrices = localizedPrices,
            winbackFallback = winbackOffer.fallbackPrice,
            annualFallback = annualOffer.fallbackPrice,
            languageCode = lang
        )
    }
    val isSelectedOfferLoaded = productOffers.containsKey(selectedOffer.productId)
    val selectedHasFreeTrial = when {
        selectedOffer.isLifetime -> false
        selectedPlayOffer != null -> selectedPlayOffer.hasFreeTrial
        else -> selectedOffer.hasFreeTrial
    }
    val selectedTrialDays = selectedPlayOffer?.freeTrialDays ?: if (selectedHasFreeTrial) 7 else null
    val isSelectingCurrentPlan = membership.isPro &&
        !membership.isLifetime &&
        currentActiveProductId == selectedOffer.productId

    fun openManageSubscriptions() {
        PeelHaptics.soft(context)
        val url = BillingClientWrapper.manageSubscriptionsUrl(currentActiveProductId)
        runCatching { uriHandler.openUri(url) }
    }

    LaunchedEffect(Unit) {
        billingWrapper.connectIfNeeded()
        billingWrapper.refreshProducts()
        analytics.track(
            eventName = "paywall_view",
            props = mapOf("is_pro" to appState.isPro.toString()),
            optedOut = appState.analyticsOptOut
        )
        analytics.flush(appStore.remoteClient, appState.analyticsOptOut)
    }

    fun handleRetryCatalog() {
        PeelHaptics.soft(context)
        scope.launch {
            billingWrapper.connectIfNeeded()
            billingWrapper.refreshProducts()
        }
    }

    fun handleRestorePurchases() {
        if (isRestoring) return
        isRestoring = true
        PeelHaptics.soft(context)
        scope.launch {
            val status = billingWrapper.restorePurchasesWithStatus()
            appStore.syncOnForeground()
            isRestoring = false
            val (msgKey, sticker) = when (status) {
                BillingRestoreStatus.RESTORED -> "paywall.current" to UIStickerAsset.BADGE_PRO_CROWN.key
                BillingRestoreStatus.NO_ACTIVE_PURCHASES -> "android.paywall.noPurchases" to null
                BillingRestoreStatus.PENDING -> "android.paywall.purchasePending" to null
                BillingRestoreStatus.ACCOUNT_CONFLICT -> "android.paywall.accountConflict" to null
                BillingRestoreStatus.VERIFICATION_FAILED -> "android.paywall.verifyPending" to null
                BillingRestoreStatus.SERVICE_UNAVAILABLE -> "android.paywall.unavailable" to null
            }
            callbacks.onShowToast(L10n.text(msgKey, lang), sticker, null, null)
        }
    }

    fun handlePurchaseOffer(targetOffer: ProSkuOffer, closeOnSuccess: Boolean = false) {
        if (membership.isLifetime || isPurchasing) return
        if (!closeOnSuccess && isSelectingCurrentPlan) {
            openManageSubscriptions()
            return
        }
        isPurchasing = true
        analytics.track(
            eventName = if (closeOnSuccess) "paywall_winback_purchase_tap" else "paywall_purchase_tap",
            props = mapOf("offer_id" to targetOffer.productId),
            optedOut = appState.analyticsOptOut
        )
        scope.launch {
            val outcome = billingWrapper.purchaseOfferWithOutcome(
                activity = context.findActivity(),
                offer = targetOffer
            )
            appStore.syncOnForeground()
            isPurchasing = false
            when (outcome) {
                BillingPurchaseOutcome.PURCHASED,
                BillingPurchaseOutcome.ALREADY_OWNED -> {
                    didPurchaseInSession = true
                    analytics.track(
                        eventName = AnalyticsEventName.PAYWALL_PURCHASE_SUCCESS,
                        props = mapOf(
                            AnalyticsParamKey.OFFER_ID to targetOffer.productId,
                            AnalyticsParamKey.IS_LIFETIME to (targetOffer.productId == LIFETIME_PRODUCT_ID).toString()
                        ),
                        optedOut = appState.analyticsOptOut
                    )
                    PeelHaptics.celebrate(context)
                    SoundPlayer.play(EditorSFX.CHIME)
                    callbacks.onShowToast(
                        L10n.text("paywall.current", lang),
                        UIStickerAsset.BADGE_PRO_CROWN.key,
                        null,
                        null
                    )
                    if (closeOnSuccess) {
                        onDismiss()
                    }
                }
                BillingPurchaseOutcome.PENDING -> {
                    callbacks.onShowToast(
                        L10n.text("android.paywall.purchasePending", lang),
                        null,
                        null,
                        null
                    )
                }
                BillingPurchaseOutcome.ACCOUNT_CONFLICT -> {
                    callbacks.onShowToast(
                        L10n.text("android.paywall.accountConflict", lang),
                        null,
                        null,
                        null
                    )
                }
                BillingPurchaseOutcome.VERIFICATION_FAILED -> {
                    callbacks.onShowToast(
                        L10n.text("android.paywall.verifyPending", lang),
                        null,
                        null,
                        null
                    )
                }
                BillingPurchaseOutcome.USER_CANCELED -> Unit
                BillingPurchaseOutcome.UNAVAILABLE,
                BillingPurchaseOutcome.ERROR -> {
                    callbacks.onShowToast(L10n.text("android.paywall.unavailable", lang), null, null, null)
                }
            }
            analytics.flush(appStore.remoteClient, appState.analyticsOptOut)
        }
    }

    fun handleCloseButton() {
        PeelHaptics.soft(context)
        val canPresentWinback = !showingWinback && !membership.isPro &&
            !didPurchaseInSession && !hasTriggeredWinbackInSession
        val hasVerifiedOffer = isWinbackOfferVerified &&
            winbackPresentation != null &&
            appStore.shouldPresentWinback()
        if (canPresentWinback && hasVerifiedOffer) {
            hasTriggeredWinbackInSession = true
            appStore.markWinbackPresented()
            analytics.track(
                eventName = "paywall_winback_view",
                props = mapOf("trigger" to "dismiss_intercept"),
                optedOut = appState.analyticsOptOut
            )
            showingWinback = true
            return
        }
        onDismiss()
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.paperCream,
        dragHandle = null
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(0.96f)
                .navigationBarsPadding()
        ) {
            PaperGrainOverlay(opacity = 0.06f, seed = 0x50524F36L, modifier = Modifier.matchParentSize())

            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 18.dp, vertical = 12.dp)
            ) {
                if (showingWinback && isWinbackOfferVerified && winbackPresentation != null) {
                    PaywallWinbackSection(
                        appState = appState,
                        offerPresentation = winbackPresentation,
                        allowMotion = allowMotion,
                        isRestoring = isRestoring,
                        isPurchasing = isPurchasing,
                        onRestore = ::handleRestorePurchases,
                        onClaimOffer = { handlePurchaseOffer(winbackOffer, closeOnSuccess = true) },
                        onDismiss = onDismiss,
                        onOpenPrivacy = {
                            PeelHaptics.soft(context)
                            activeLegalTopic = PaywallLegalTopic.PRIVACY
                        },
                        onOpenTerms = {
                            PeelHaptics.soft(context)
                            activeLegalTopic = PaywallLegalTopic.TERMS
                        }
                    )
                } else {
                    PaywallTopBar(
                        languageCode = lang,
                        isRestoring = isRestoring,
                        onRestore = ::handleRestorePurchases,
                        onClose = ::handleCloseButton
                    )

                    PaywallHeroAuroraWindow(
                        appState = appState,
                        allowMotion = allowMotion,
                        languageCode = lang
                    )

                    PaywallHeadlineBlock(
                        penguinName = appState.penguinDisplayName,
                        isPro = appState.isPro,
                        languageCode = lang
                    )

                    if (membership.isPro || membership.alertKind == ProExpiryAlertKind.RECENTLY_EXPIRED) {
                        PaywallMembershipStatusBanner(
                            membership = membership,
                            languageCode = lang,
                            onManageSubscription = ::openManageSubscriptions
                        )
                    }

                    if (hasPendingPurchase) {
                        PaywallNoticeStrip(
                            text = L10n.text("android.paywall.pendingBanner", lang),
                            tint = colors.butterSoft,
                            borderColor = colors.lavender.copy(alpha = 0.5f),
                            textColor = colors.ink
                        )
                    }

                    if (catalogState == BillingCatalogState.UNAVAILABLE && productOffers.isEmpty()) {
                        PaywallNoticeStrip(
                            text = L10n.text("android.paywall.retryPrice", lang),
                            tint = colors.coral.copy(alpha = 0.14f),
                            borderColor = colors.coral.copy(alpha = 0.45f),
                            textColor = colors.ink,
                            onClick = ::handleRetryCatalog
                        )
                    }

                    PaywallPerkStickerGrid(languageCode = lang)

                    PaywallPricingTicketsSection(
                        annualOffer = annualOffer,
                        weeklyOffer = weeklyOffer,
                        monthlyOffer = monthlyOffer,
                        lifetimeOffer = lifetimeOffer,
                        showWeeklyOption = shouldDisplayWeekly,
                        showLifetimeOption = shouldDisplayLifetime,
                        localizedPrices = localizedPrices,
                        productOffers = productOffers,
                        annualSavingsPercent = annualSavingsPercent,
                        selectedOfferId = selectedOffer.productId,
                        currentActiveProductId = if (membership.isPro) currentActiveProductId else null,
                        isLifetimeOwned = membership.isLifetime,
                        languageCode = lang,
                        onSelectOffer = { offerId ->
                            if (selectedOfferId != offerId) {
                                PeelHaptics.selection(context)
                                selectedOfferId = offerId
                            }
                        }
                    )

                    PaywallPrimaryCtaFooter(
                        selectedOffer = selectedOffer,
                        displayPrice = localizedPrices[selectedOffer.productId].orEmpty(),
                        hasFreeTrial = selectedHasFreeTrial,
                        trialDays = selectedTrialDays,
                        isCatalogLoading = catalogState == BillingCatalogState.LOADING && productOffers.isEmpty(),
                        isPriceLoaded = isSelectedOfferLoaded,
                        isLifetimeOwned = membership.isLifetime,
                        isAlreadyPro = membership.isPro,
                        isSelectingCurrentPlan = isSelectingCurrentPlan,
                        isPurchasing = isPurchasing,
                        languageCode = lang,
                        onPurchase = {
                            if (isSelectedOfferLoaded || isSelectingCurrentPlan) {
                                handlePurchaseOffer(selectedOffer)
                            } else {
                                handleRetryCatalog()
                            }
                        },
                        onOpenPrivacy = {
                            PeelHaptics.soft(context)
                            activeLegalTopic = PaywallLegalTopic.PRIVACY
                        },
                        onOpenTerms = {
                            PeelHaptics.soft(context)
                            activeLegalTopic = PaywallLegalTopic.TERMS
                        }
                    )

                    Spacer(modifier = Modifier.height(16.dp))
                }
            }
        }
    }

    val legalTopic = activeLegalTopic
    if (legalTopic != null) {
        PaywallLegalSheet(
            topic = legalTopic,
            languageCode = lang,
            onDismiss = { activeLegalTopic = null }
        )
    }
}

@Composable
internal fun PaywallTopBar(
    languageCode: String,
    isRestoring: Boolean,
    onRestore: () -> Unit,
    onClose: () -> Unit
) {
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(
            text = L10n.text("paywallv2.restoreShort", languageCode),
            style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.Medium).copy(
                textDecoration = TextDecoration.Underline
            ),
            color = colors.inkSecondary,
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 40.dp)
                .clickable(enabled = !isRestoring, onClick = onRestore)
                .padding(vertical = 8.dp)
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 36.dp)
                .clip(CircleShape)
                .background(colors.canvas)
                .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.8f)), CircleShape)
                .clickable(onClick = onClose)
                .padding(horizontal = 13.dp, vertical = 7.dp)
        ) {
            Text(
                text = L10n.text("common.close", languageCode),
                style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1
            )
            Icon(
                imageVector = Icons.Default.Close,
                contentDescription = L10n.text("common.close", languageCode),
                tint = colors.ink,
                modifier = Modifier.size(13.dp)
            )
        }
    }
}

@Composable
private fun PaywallHeroAuroraWindow(
    appState: PeelAppState,
    allowMotion: Boolean,
    languageCode: String
) {
    val context = LocalContext.current
    val colors = Palette.current
    val outerPortalShape = remember { ArchedCottagePortalShape(bottomCornerDp = 16f, insetDp = 0f) }
    val innerPortalShape = remember { ArchedCottagePortalShape(bottomCornerDp = 14f, insetDp = 3f) }
    val wallBmp = remember(context) { AssetBitmapCache.load(context, "scene_wall_wood") }
    val windowBmp = remember(context) { AssetBitmapCache.load(context, "scene_window_arch") }
    val floorBmp = remember(context) { AssetBitmapCache.load(context, "scene_floor_oak") }

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier.fillMaxWidth()
    ) {
        Box(
            contentAlignment = Alignment.BottomCenter,
            modifier = Modifier.padding(bottom = 10.dp)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(width = 228.dp, height = 198.dp)
                    .shadow(10.dp, outerPortalShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                    .clip(outerPortalShape)
                    .border(BorderStroke(2.2.dp, colors.woodDark.copy(alpha = 0.65f)), outerPortalShape)
                    .border(BorderStroke(2.5.dp, colors.woodWarm.copy(alpha = 0.75f)), innerPortalShape)
            ) {
                AuroraNightSkyCanvas(
                    animated = allowMotion,
                    modifier = Modifier.fillMaxSize()
                )

                if (wallBmp != null) {
                    Image(
                        bitmap = wallBmp,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        alpha = if (colors.isDark) 0.08f else 0.16f,
                        modifier = Modifier.fillMaxSize()
                    )
                }

                if (windowBmp != null) {
                    Image(
                        bitmap = windowBmp,
                        contentDescription = null,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier
                            .size(width = 205.dp, height = 174.dp)
                            .offset(y = (-4).dp)
                    )
                }

                Box(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .height(32.dp)
                ) {
                    if (floorBmp != null) {
                        Image(
                            bitmap = floorBmp,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(colors.woodWarm)
                        )
                    }
                }
            }

            InteractivePenguinView(
                penguinState = appState.penguinState,
                baseState = PenguinAnimState.ROYAL_POSE,
                propOverride = PenguinRigPropOverride.royal,
                size = 148.dp,
                allowDrag = false,
                allowWander = false,
                showGroundShadow = false,
                modifier = Modifier.offset(y = 12.dp)
            )
        }

        WaxSealBadge(
            text = formatWaxSealLabel(L10n.text("platform.paywall.zeroAds", languageCode)),
            size = 88.dp,
            rotationDegrees = 7f,
            tint = colors.buttonSage,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(x = 98.dp, y = 12.dp)
        )
    }
}

@Composable
internal fun AuroraNightSkyCanvas(
    animated: Boolean,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    var timeSec by remember { mutableDoubleStateOf(1.4) }

    LaunchedEffect(animated) {
        if (!animated) return@LaunchedEffect
        var lastNanos = 0L
        while (isActive) {
            withFrameNanos { nanos ->
                if (lastNanos != 0L) {
                    timeSec += ((nanos - lastNanos) / 1_000_000_000.0).coerceIn(0.0, 0.06)
                }
                lastNanos = nanos
            }
        }
    }

    val skyBrush = remember {
        Brush.verticalGradient(
            colors = listOf(
                Color(0xFF171A2E),
                Color(0xFF242B4A),
                Color(0xFF283E5C)
            )
        )
    }
    val starColor = Color(0xFFFFF5D6)

    Canvas(modifier = modifier.background(skyBrush)) {
        drawAuroraRibbon(
            yBase = size.height * 0.34f,
            amplitude = 16.dp.toPx(),
            phase = timeSec * 0.55,
            thickness = 36.dp.toPx(),
            color = colors.waxSage.copy(alpha = 0.62f)
        )
        drawAuroraRibbon(
            yBase = size.height * 0.22f,
            amplitude = 12.dp.toPx(),
            phase = -timeSec * 0.42 + 1.8,
            thickness = 28.dp.toPx(),
            color = colors.lavender.copy(alpha = 0.56f)
        )
        drawAuroraRibbon(
            yBase = size.height * 0.45f,
            amplitude = 10.dp.toPx(),
            phase = timeSec * 0.35 + 3.1,
            thickness = 22.dp.toPx(),
            color = colors.cottageGlow.copy(alpha = 0.28f)
        )

        val stars = listOf(
            floatArrayOf(0.54f, 0.15f, 7.0f, 0.0f),
            floatArrayOf(0.28f, 0.28f, 5.5f, 1.3f),
            floatArrayOf(0.75f, 0.42f, 6.5f, 2.4f),
            floatArrayOf(0.22f, 0.48f, 5.0f, 3.6f),
            floatArrayOf(0.66f, 0.23f, 4.2f, 4.8f),
            floatArrayOf(0.42f, 0.20f, 4.0f, 5.5f)
        )
        for (starSpec in stars) {
            val pulse = (0.65 + 0.35 * sin(timeSec * 2.1 + starSpec[3])).toFloat()
            val cx = size.width * starSpec[0]
            val cy = size.height * starSpec[1]
            val r = starSpec[2].dp.toPx() * (0.82f + 0.25f * pulse)
            val starPath = Path().apply {
                moveTo(cx, cy - r)
                quadraticTo(cx + r * 0.24f, cy - r * 0.24f, cx + r, cy)
                quadraticTo(cx + r * 0.24f, cy + r * 0.24f, cx, cy + r)
                quadraticTo(cx - r * 0.24f, cy + r * 0.24f, cx - r, cy)
                quadraticTo(cx - r * 0.24f, cy - r * 0.24f, cx, cy - r)
                close()
            }
            drawPath(path = starPath, color = starColor.copy(alpha = pulse))
        }
    }
}

private fun DrawScope.drawAuroraRibbon(
    yBase: Float,
    amplitude: Float,
    phase: Double,
    thickness: Float,
    color: Color
) {
    val path = Path()
    val steps = 18
    for (i in 0..steps) {
        val t = i.toFloat() / steps.toFloat()
        val x = t * size.width
        val y = yBase + (sin(t * PI * 2.1 + phase) * amplitude).toFloat()
        if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
    }
    drawPath(
        path = path,
        color = color,
        style = Stroke(width = thickness, cap = StrokeCap.Round, join = StrokeJoin.Round)
    )
}

@Composable
private fun PaywallHeadlineBlock(
    penguinName: String,
    isPro: Boolean,
    languageCode: String
) {
    val colors = Palette.current
    val rawHeadline = L10n.format("paywallv2.headline", languageCode, penguinName)
    val headline = if (languageCode.lowercase().startsWith("zh")) {
        rawHeadline
            .replace("让 $penguinName 的", "让${penguinName}的")
            .replace("让  $penguinName  的", "让${penguinName}的")
    } else {
        rawHeadline
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Text(
            text = headline,
            style = PeelTypography.pageTitle,
            color = colors.ink,
            textAlign = TextAlign.Center
        )

        if (isPro) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.sageSoft)
                    .border(BorderStroke(1.dp, colors.waxSage.copy(alpha = 0.55f)), CircleShape)
                    .padding(horizontal = 12.dp, vertical = 5.dp)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 18.dp)
                Text(
                    text = L10n.text("paywall.current", languageCode),
                    style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Bold),
                    color = colors.waxSage
                )
            }
        }
    }
}

@Composable
private fun PaywallPerkStickerGrid(languageCode: String) {
    val colors = Palette.current
    val rows = remember { paywallPerks.chunked(3) }

    Column(
        verticalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp)
    ) {
        rows.forEach { rowItems ->
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                rowItems.forEach { perk ->
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        StickerArtwork(assetKey = perk.assetKey, size = 48.dp)
                        Text(
                            text = L10n.text(perk.labelKey, languageCode),
                            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                            color = colors.ink,
                            textAlign = TextAlign.Center,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PaywallMembershipStatusBanner(
    membership: ProMembershipStatus,
    languageCode: String,
    onManageSubscription: () -> Unit
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(14.dp)
    val isExpired = !membership.isPro && membership.alertKind == ProExpiryAlertKind.RECENTLY_EXPIRED
    val isExpiringSoon = membership.isPro && membership.alertKind == ProExpiryAlertKind.EXPIRING_SOON
    val bgColor = when {
        isExpired || isExpiringSoon -> colors.coral.copy(alpha = 0.14f)
        else -> colors.sageSoft.copy(alpha = 0.72f)
    }
    val borderColor = when {
        isExpired || isExpiringSoon -> colors.coral.copy(alpha = 0.55f)
        else -> colors.waxSage.copy(alpha = 0.55f)
    }

    val planLabel = when (membership.tier) {
        ProPlanTier.WEEKLY -> L10n.text("paywall.weekly", languageCode)
        ProPlanTier.MONTHLY -> L10n.text("paywall.monthly", languageCode)
        ProPlanTier.ANNUAL -> L10n.text("paywall.annual", languageCode)
        ProPlanTier.LIFETIME -> L10n.text("paywall.lifetime", languageCode)
        ProPlanTier.ADMIN_GRANT -> L10n.text("android.paywall.adminGrant", languageCode)
        ProPlanTier.NONE -> L10n.text("shelf.pro", languageCode)
    }
    val formattedDate = membership.expiresAtEpochMillis?.let(::formatIsoDate)
    val statusDetail = when {
        isExpired -> L10n.text("android.paywall.expiredBanner", languageCode)
        membership.isLifetime -> L10n.text("android.paywall.lifetimeForever", languageCode)
        isExpiringSoon && membership.daysRemaining != null ->
            L10n.format("android.paywall.expiringSoon", languageCode, membership.daysRemaining.toString())
        membership.isAutoRenewing && formattedDate != null ->
            L10n.format("android.paywall.renewsOn", languageCode, formattedDate)
        formattedDate != null ->
            L10n.format("android.paywall.expiresOn", languageCode, formattedDate)
        else -> L10n.text("paywall.current", languageCode)
    }
    val showManageButton = membership.isPro &&
        !membership.isLifetime &&
        membership.tier != ProPlanTier.ADMIN_GRANT

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(bgColor)
            .border(BorderStroke(1.dp, borderColor), shape)
            .padding(horizontal = 14.dp, vertical = 10.dp)
    ) {
        StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 24.dp)
        Column(
            verticalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = if (isExpired) {
                    statusDetail
                } else {
                    "${L10n.text("android.paywall.currentPlan", languageCode)} · $planLabel"
                },
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Bold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (!isExpired) {
                Text(
                    text = statusDetail,
                    style = PeelTypography.caption(),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        if (showManageButton) {
            Text(
                text = L10n.text("android.paywall.manageSubscription", languageCode),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
                color = colors.lavender,
                maxLines = 1,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.paperCream.copy(alpha = 0.92f))
                    .border(BorderStroke(1.dp, colors.lavender.copy(alpha = 0.55f)), CircleShape)
                    .clickable(onClick = onManageSubscription)
                    .padding(horizontal = 10.dp, vertical = 5.dp)
            )
        }
    }
}

@Composable
private fun PaywallNoticeStrip(
    text: String,
    tint: Color,
    borderColor: Color,
    textColor: Color,
    onClick: (() -> Unit)? = null
) {
    val shape = RoundedCornerShape(12.dp)
    val baseModifier = Modifier
        .fillMaxWidth()
        .clip(shape)
        .background(tint)
        .border(BorderStroke(1.dp, borderColor), shape)
        .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
        .padding(horizontal = 14.dp, vertical = 9.dp)

    Text(
        text = text,
        style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
        color = textColor,
        textAlign = TextAlign.Center,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
        modifier = baseModifier
    )
}

@Composable
private fun PaywallPricingTicketsSection(
    annualOffer: ProSkuOffer,
    weeklyOffer: ProSkuOffer,
    monthlyOffer: ProSkuOffer,
    lifetimeOffer: ProSkuOffer,
    showWeeklyOption: Boolean,
    showLifetimeOption: Boolean,
    localizedPrices: Map<String, String>,
    productOffers: Map<String, BillingProductOffer>,
    annualSavingsPercent: Int?,
    selectedOfferId: String,
    currentActiveProductId: String?,
    isLifetimeOwned: Boolean,
    languageCode: String,
    onSelectOffer: (String) -> Unit
) {
    val annualPlay = productOffers[annualOffer.productId]
    val annualTrialDays = when {
        annualPlay != null -> if (annualPlay.hasFreeTrial) annualPlay.freeTrialDays ?: 7 else null
        else -> if (annualOffer.hasFreeTrial) 7 else null
    }
    val annualBadgeText = if (annualSavingsPercent != null) {
        L10n.format("android.paywall.savePercent", languageCode, "${annualSavingsPercent}%")
    } else {
        L10n.text("paywallv2.bestValue", languageCode)
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        AnnualTicketCard(
            offer = annualOffer,
            displayPrice = localizedPrices[annualOffer.productId] ?: "—",
            trialDays = annualTrialDays,
            badgeText = if (currentActiveProductId == annualOffer.productId) {
                L10n.text("android.paywall.currentPlan", languageCode)
            } else {
                annualBadgeText
            },
            isSelected = selectedOfferId == annualOffer.productId,
            enabled = !isLifetimeOwned,
            languageCode = languageCode,
            onClick = { onSelectOffer(annualOffer.productId) }
        )

        Row(
            horizontalArrangement = Arrangement.spacedBy(if (showWeeklyOption) 8.dp else 10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            if (showWeeklyOption) {
                CompactTicketCard(
                    offer = weeklyOffer,
                    displayPrice = localizedPrices[weeklyOffer.productId] ?: "—",
                    isCurrentPlan = currentActiveProductId == weeklyOffer.productId,
                    isSelected = selectedOfferId == weeklyOffer.productId,
                    enabled = !isLifetimeOwned,
                    languageCode = languageCode,
                    onClick = { onSelectOffer(weeklyOffer.productId) },
                    modifier = Modifier.weight(1f)
                )
            }
            CompactTicketCard(
                offer = monthlyOffer,
                displayPrice = localizedPrices[monthlyOffer.productId] ?: "—",
                isCurrentPlan = currentActiveProductId == monthlyOffer.productId,
                isSelected = selectedOfferId == monthlyOffer.productId,
                enabled = !isLifetimeOwned,
                languageCode = languageCode,
                onClick = { onSelectOffer(monthlyOffer.productId) },
                modifier = Modifier.weight(1f)
            )
            if (showLifetimeOption) {
                CompactTicketCard(
                    offer = lifetimeOffer,
                    displayPrice = localizedPrices[lifetimeOffer.productId] ?: "—",
                    isCurrentPlan = currentActiveProductId == lifetimeOffer.productId,
                    isSelected = selectedOfferId == lifetimeOffer.productId,
                    enabled = !isLifetimeOwned,
                    languageCode = languageCode,
                    onClick = { onSelectOffer(lifetimeOffer.productId) },
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Suppress("UNUSED_PARAMETER")
private fun buildWinbackPresentation(
    winbackPlayOffer: BillingProductOffer?,
    annualPlayOffer: BillingProductOffer?,
    localizedPrices: Map<String, String>,
    winbackFallback: String,
    annualFallback: String,
    languageCode: String
): WinbackOfferPresentation? {
    val introPrice = winbackPlayOffer?.introFormattedPrice?.takeIf { it.isNotBlank() } ?: return null
    val introMicros = winbackPlayOffer.introPriceAmountMicros?.takeIf { it > 0L } ?: return null
    val regularMicros = winbackPlayOffer.priceAmountMicros.takeIf { it > introMicros }
        ?: annualPlayOffer?.priceAmountMicros?.takeIf { it > introMicros }
        ?: return null
    val renewalPrice = winbackPlayOffer.formattedPrice.takeIf { it.isNotBlank() }
        ?: annualPlayOffer?.formattedPrice?.takeIf { it.isNotBlank() }
        ?: localizedPrices[ANNUAL_PRODUCT_ID]?.takeIf { it.isNotBlank() }
        ?: return null
    val discount = PaywallPricingPolicy.discountPercent(regularMicros, introMicros) ?: return null
    val monthlyAmount = (introMicros.toDouble() / 1_000_000.0) / 12.0
    val currencyCode = winbackPlayOffer.priceCurrencyCode.takeIf { it.isNotBlank() } ?: "USD"
    val formattedMonthly = runCatching {
        NumberFormat.getCurrencyInstance(Locale.getDefault()).apply {
            currency = Currency.getInstance(currencyCode)
        }.format(monthlyAmount)
    }.getOrDefault(String.format(Locale.US, "$%.2f", monthlyAmount))
    val monthlyText = L10n.format("paywallv2.winback.perMonth", languageCode, formattedMonthly)
    return WinbackOfferPresentation(
        displayPrice = introPrice,
        renewalPrice = renewalPrice,
        monthlyEquivalentText = monthlyText,
        discountPercent = discount
    )
}

@Composable
private fun AnnualTicketCard(
    offer: ProSkuOffer,
    displayPrice: String,
    trialDays: Int?,
    badgeText: String,
    isSelected: Boolean,
    enabled: Boolean,
    languageCode: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val outerShape = remember { CottonTicketShape(cornerRadiusDp = 14f, notchRadiusDp = 8f) }
    val ribbonShape = remember { BestValueRibbonShape() }
    val fill = if (isSelected) colors.butterSoft else colors.paperCream
    val borderColor = if (isSelected) colors.lavender else colors.stitchLine.copy(alpha = 0.85f)
    val dashColor = if (isSelected) colors.lavender.copy(alpha = 0.45f) else colors.stitchLine.copy(alpha = 0.42f)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 6.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 74.dp)
                .shadow(
                    elevation = if (isSelected) 7.dp else 3.dp,
                    shape = outerShape,
                    ambientColor = colors.shadow,
                    spotColor = colors.shadow
                )
                .clip(outerShape)
                .background(fill)
                .border(BorderStroke(if (isSelected) 2.4.dp else 1.3.dp, borderColor), outerShape)
                .drawBehind {
                    val innerPath = CottonTicketShape.buildTicketPath(
                        totalW = size.width,
                        totalH = size.height,
                        insetPx = 4.5.dp.toPx(),
                        rawCr = 14.dp.toPx(),
                        rawNr = 8.dp.toPx()
                    )
                    drawPath(
                        path = innerPath,
                        color = dashColor,
                        style = Stroke(
                            width = 0.9.dp.toPx(),
                            pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                        )
                    )
                }
                .clickable(enabled = enabled, onClick = onClick)
        ) {
            PaperGrainOverlay(opacity = 0.045f, seed = 0x5952544BL, modifier = Modifier.matchParentSize())

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 15.dp)
            ) {
                Column(
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = L10n.text(offer.titleKey, languageCode),
                        style = PeelTypography.handwritten(23f),
                        color = colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (trialDays != null && trialDays > 0) {
                        val trialLabel = if (trialDays == 7) {
                            L10n.text("paywallv2.trialSubtitle", languageCode)
                        } else {
                            L10n.format("android.paywall.trialDays", languageCode, trialDays.toString())
                        }
                        Text(
                            text = trialLabel,
                            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Medium),
                            color = colors.inkSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                Text(
                    text = displayPrice,
                    style = PeelTypography.fishDigits.copy(fontSize = 24.sp, fontWeight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    modifier = Modifier.padding(top = 6.dp)
                )
            }
        }

        Text(
            text = badgeText,
            style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
            color = colors.stickerWhite,
            maxLines = 1,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 3.dp, y = (-9).dp)
                .shadow(2.dp, ribbonShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(ribbonShape)
                .background(colors.lavender)
                .padding(start = 14.dp, end = 12.dp, top = 4.dp, bottom = 4.dp)
        )
    }
}

@Composable
private fun CompactTicketCard(
    offer: ProSkuOffer,
    displayPrice: String,
    isCurrentPlan: Boolean,
    isSelected: Boolean,
    enabled: Boolean,
    languageCode: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val outerShape = remember { CottonTicketShape(cornerRadiusDp = 12f, notchRadiusDp = 5.5f) }
    val fill = if (isSelected) colors.butterSoft else colors.paperCream
    val borderColor = when {
        isSelected -> colors.lavender
        isCurrentPlan -> colors.waxSage
        else -> colors.stitchLine.copy(alpha = 0.85f)
    }
    val dashColor = if (isSelected) colors.lavender.copy(alpha = 0.45f) else colors.stitchLine.copy(alpha = 0.4f)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .defaultMinSize(minHeight = 64.dp)
            .shadow(
                elevation = if (isSelected) 5.dp else 2.5.dp,
                shape = outerShape,
                ambientColor = colors.shadow,
                spotColor = colors.shadow
            )
            .clip(outerShape)
            .background(fill)
            .border(BorderStroke(if (isSelected) 2.2.dp else 1.2.dp, borderColor), outerShape)
            .drawBehind {
                val innerPath = CottonTicketShape.buildTicketPath(
                    totalW = size.width,
                    totalH = size.height,
                    insetPx = 3.5.dp.toPx(),
                    rawCr = 12.dp.toPx(),
                    rawNr = 5.5.dp.toPx()
                )
                drawPath(
                    path = innerPath,
                    color = dashColor,
                    style = Stroke(
                        width = 0.8.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.5.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 11.dp)
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            Text(
                text = L10n.text(offer.titleKey, languageCode),
                style = PeelTypography.handwritten(16.5f),
                color = colors.ink,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = displayPrice,
                style = PeelTypography.fishDigits.copy(fontSize = 16.sp, fontWeight = FontWeight.Bold),
                color = colors.ink,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun PaywallPrimaryCtaFooter(
    selectedOffer: ProSkuOffer,
    displayPrice: String,
    hasFreeTrial: Boolean,
    trialDays: Int?,
    isCatalogLoading: Boolean,
    isPriceLoaded: Boolean,
    isLifetimeOwned: Boolean,
    isAlreadyPro: Boolean,
    isSelectingCurrentPlan: Boolean,
    isPurchasing: Boolean,
    languageCode: String,
    onPurchase: () -> Unit,
    onOpenPrivacy: () -> Unit,
    onOpenTerms: () -> Unit
) {
    val colors = Palette.current
    val ctaLabel = when {
        isLifetimeOwned -> L10n.text("paywall.current", languageCode)
        isCatalogLoading -> L10n.text("android.paywall.loadingPrice", languageCode)
        !isPriceLoaded && !isSelectingCurrentPlan -> L10n.text("android.paywall.retryPrice", languageCode)
        isSelectingCurrentPlan -> L10n.text("android.paywall.manageSubscription", languageCode)
        isAlreadyPro && !selectedOffer.isLifetime -> L10n.text("android.paywall.changePlan", languageCode)
        selectedOffer.productId == ANNUAL_PRODUCT_ID && !hasFreeTrial ->
            L10n.text("android.paywall.ctaAnnual", languageCode)
        else -> L10n.text(selectedOffer.ctaKey, languageCode)
    }
    val renewalNotice = when {
        selectedOffer.isLifetime -> L10n.text("platform.paywall.zeroAds", languageCode)
        displayPrice.isBlank() -> L10n.text("android.paywall.loadingPrice", languageCode)
        selectedOffer.productId == ANNUAL_PRODUCT_ID && !hasFreeTrial ->
            L10n.format("android.paywall.autoRenewAnnual", languageCode, displayPrice)
        selectedOffer.productId == ANNUAL_PRODUCT_ID && trialDays != null && trialDays != 7 ->
            L10n.format("android.paywall.autoRenewAnnual", languageCode, displayPrice)
        else -> L10n.format(selectedOffer.renewNoticeKey, languageCode, displayPrice)
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 2.dp)
    ) {
        StitchedPillButton(
            text = ctaLabel,
            onClick = onPurchase,
            role = if (isLifetimeOwned || isSelectingCurrentPlan) StitchedPillRole.SAGE else StitchedPillRole.PRIMARY,
            fullWidth = true,
            enabled = !isLifetimeOwned && !isPurchasing && !isCatalogLoading,
            leadingSticker = if (isLifetimeOwned) UIStickerAsset.BADGE_PRO_CROWN.key else null
        )

        Text(
            text = renewalNotice,
            style = PeelTypography.caption(),
            color = colors.inkSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                text = L10n.text("paywallv2.privacyLink", languageCode),
                style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                color = colors.inkSecondary,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable(onClick = onOpenPrivacy)
                    .padding(vertical = 6.dp)
            )

            Text(
                text = "·",
                style = PeelTypography.caption(),
                color = colors.inkTertiary
            )

            Text(
                text = L10n.text("paywallv2.termsLink", languageCode),
                style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                color = colors.inkSecondary,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable(onClick = onOpenTerms)
                    .padding(vertical = 6.dp)
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PaywallLegalSheet(
    topic: PaywallLegalTopic,
    languageCode: String,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val titleKey = if (topic == PaywallLegalTopic.PRIVACY) {
        "paywallv2.privacyLink"
    } else {
        "paywallv2.termsLink"
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
        ) {
            MarketSheetTopBar(
                title = L10n.text(titleKey, languageCode),
                closeLabel = L10n.text("common.close", languageCode),
                onClose = onDismiss
            )

            PaywallLegalCardContent(
                topic = topic,
                languageCode = languageCode
            )
        }
    }
}

@Composable
private fun PaywallLegalCardContent(
    topic: PaywallLegalTopic,
    languageCode: String
) {
    val colors = Palette.current
    val uriHandler = LocalUriHandler.current
    val legalUrl = if (topic == PaywallLegalTopic.PRIVACY) {
        TopOnAdConfig.PRIVACY_POLICY_URL
    } else {
        TopOnAdConfig.TERMS_OF_SERVICE_URL
    }

    fun handleOpenPlayTerms() {
        runCatching { uriHandler.openUri(PLAY_TERMS_URL) }
    }

    fun handleOpenLegalUrl() {
        runCatching { uriHandler.openUri(legalUrl) }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(20.dp)
    ) {
        DeckledPaperCard(
            seed = 37,
            contentPadding = PaddingValues(18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = resolveLegalBody(topic, languageCode),
                    style = PeelTypography.body(sizeSp = 14.5f),
                    color = colors.ink
                )

                HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.5f))
                ExternalLegalLinkRow(
                    label = resolveLegalLinkTitle(topic, languageCode),
                    onOpenLink = ::handleOpenLegalUrl
                )
                if (topic == PaywallLegalTopic.TERMS) {
                    HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.5f))
                    ExternalLegalLinkRow(
                        label = resolvePlayTermsLinkTitle(languageCode),
                        onOpenLink = ::handleOpenPlayTerms
                    )
                }
            }
        }
        Spacer(modifier = Modifier.height(16.dp))
    }
}

@Composable
private fun ExternalLegalLinkRow(
    label: String,
    onOpenLink: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier
            .defaultMinSize(minHeight = 40.dp)
            .clickable(onClick = onOpenLink)
            .padding(vertical = 6.dp)
    ) {
        Text(
            text = label,
            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.Bold),
            color = colors.lavender
        )
        Icon(
            imageVector = Icons.AutoMirrored.Filled.OpenInNew,
            contentDescription = null,
            tint = colors.lavender,
            modifier = Modifier.size(16.dp)
        )
    }
}

private fun formatIsoDate(epochMillis: Long): String =
    DateTimeFormatter.ISO_LOCAL_DATE.format(
        Instant.ofEpochMilli(epochMillis).atZone(ZoneId.systemDefault()).toLocalDate()
    )

private fun formatWaxSealLabel(raw: String): String {
    if (raw.contains(" ")) {
        return raw.replaceFirst(" ", "\n")
    }
    if (raw.length >= 5) {
        val mid = (raw.length + 1) / 2
        return raw.substring(0, mid) + "\n" + raw.substring(mid)
    }
    return raw
}

private fun Context.findActivity(): Activity? {
    var cur: Context? = this
    while (cur is ContextWrapper) {
        if (cur is Activity) return cur
        cur = cur.baseContext
    }
    return null
}

private fun resolvePlayTermsLinkTitle(languageCode: String): String =
    when (languageCode.take(2).lowercase()) {
        "zh" -> "查看 Google Play 服务条款"
        "ja" -> "Google Play 利用規約を開く"
        "ko" -> "Google Play 서비스 약관 보기"
        "de" -> "Google Play-Nutzungsbedingungen öffnen"
        "fr" -> "Ouvrir les conditions d’utilisation Google Play"
        "es" -> "Abrir las Condiciones de Servicio de Google Play"
        else -> "Open Google Play Terms of Service"
    }

private fun resolveLegalLinkTitle(topic: PaywallLegalTopic, languageCode: String): String {
    val prefix = languageCode.take(2).lowercase()
    return if (topic == PaywallLegalTopic.PRIVACY) {
        when (prefix) {
            "zh" -> "查看完整隐私政策"
            "ja" -> "プライバシーポリシー全文を開く"
            "ko" -> "개인정보 처리방침 전문 보기"
            "de" -> "Vollständige Datenschutzerklärung öffnen"
            "fr" -> "Ouvrir la politique de confidentialité"
            "es" -> "Abrir la política de privacidad"
            else -> "Open Full Privacy Policy"
        }
    } else {
        when (prefix) {
            "zh" -> "查看完整用户协议"
            "ja" -> "利用規約全文を開く"
            "ko" -> "이용약관 전문 보기"
            "de" -> "Vollständige Nutzungsbedingungen öffnen"
            "fr" -> "Ouvrir les conditions d’utilisation"
            "es" -> "Abrir los términos de servicio"
            else -> "Open Full Terms of Service"
        }
    }
}

private fun resolveLegalBody(topic: PaywallLegalTopic, languageCode: String): String {
    val prefix = languageCode.take(2).lowercase()
    return if (topic == PaywallLegalTopic.PRIVACY) {
        resolvePrivacyBody(prefix)
    } else {
        resolveTermsBody(prefix)
    }
}

private fun resolvePrivacyBody(langPrefix: String): String = when (langPrefix) {
    "zh" ->
        "PeelPage 采用本地优先隐私设计：\n\n" +
            "1. 手账与照片隐私：所有手账标题、正文、心情打卡与照片仅存储于你的当前本机设备，" +
            "不上传至服务器，卸载应用将清除本地手账。\n" +
            "2. 账号与权益校验：匿名账号标识、小鱼干账本与会员订阅状态仅用于同步已购贴纸、" +
            "道具与会员权益，绝不包含任何个人手账内容。\n" +
            "3. 体验统计：你可随时在“设置 > 隐私与数据”中关闭匿名体验统计或清除本机全部手账数据。"
    "ja" ->
        "PeelPageはローカルファーストのプライバシー設計を採用しています。\n\n" +
            "1. 日記と写真の保護：日記本文・タイトル・気分記録・写真はこの端末内にのみ保存され、サーバーへ送信されません。\n" +
            "2. 購入と会員状態：小魚残高や購読確認には日記データは一切含まれません。\n" +
            "3. データ管理：「設定 > プライバシーとデータ」からいつでも匿名統計の停止や端末データの消去が可能です。"
    "ko" ->
        "PeelPage는 로컬 우선 개인정보 보호 설계를 따릅니다.\n\n" +
            "1. 일기 및 사진 보호: 모든 일기 본문, 제목, 기분 기록 및 사진은 이 기기 내에만 저장되며 서버로 전송되지 않습니다.\n" +
            "2. 계정 및 구독 확인: 물고기 잔액과 구독 상태 확인에는 개인 일기 내용이 전혀 포함되지 않습니다.\n" +
            "3. 데이터 관리: ‘설정 > 개인정보 및 데이터’에서 언제든 익명 통계를 끄거나 기기 데이터를 삭제할 수 있습니다."
    "de" ->
        "PeelPage schützt deine Privatsphäre lokal zuerst:\n\n" +
            "1. Tagebuch & Fotos: Alle Seiten, Titel, Stimmungen und Fotos bleiben ausschließlich auf deinem Gerät.\n" +
            "2. Konto & Abo-Prüfung: Fisch-Guthaben und Mitgliedschaftsstatus übertragen niemals Tagebuchinhalte.\n" +
            "3. Kontrolle: Unter „Einstellungen > Datenschutz & Daten“ kannst du anonyme Statistiken " +
            "jederzeit deaktivieren oder lokale Daten löschen."
    "fr" ->
        "PeelPage protège votre vie privée dès la conception :\n\n" +
            "1. Journal et photos : Vos pages, titres, humeurs et photos restent strictement sur votre appareil.\n" +
            "2. Compte et abonnement : Le solde de poissons et la vérification d’abonnement " +
            "n’incluent jamais le contenu de votre journal.\n" +
            "3. Contrôle : Vous pouvez désactiver les statistiques anonymes ou effacer les données locales " +
            "à tout moment dans « Réglages > Confidentialité et données »."
    "es" ->
        "PeelPage protege tu privacidad con un diseño local primero:\n\n" +
            "1. Diario y fotos: Tus páginas, títulos, estados de ánimo y fotos permanecen estrictamente en tu dispositivo.\n" +
            "2. Cuenta y suscripción: El saldo de peces y la verificación de suscripción " +
            "nunca incluyen el contenido de tu diario.\n" +
            "3. Control: Puedes desactivar las estadísticas anónimas o borrar los datos locales " +
            "en cualquier momento desde «Ajustes > Privacidad y datos»."
    else ->
        "PeelPage is built local-first for your privacy:\n\n" +
            "1. Journal & Photo Privacy: Your journal pages, titles, mood check-ins, and photos stay strictly on your device " +
            "and are never uploaded to PeelPage servers.\n" +
            "2. Account & Entitlements: Anonymous account IDs, fish balances, and membership checks are used solely " +
            "to sync purchased stickers, items, and Pro perks, never journal content.\n" +
            "3. Data Control: You can opt out of anonymous usage stats or erase local journal data anytime " +
            "in Settings > Privacy & Data."
}

private fun resolveTermsBody(langPrefix: String): String = when (langPrefix) {
    "zh" ->
        "Google Play 自动续订订阅与服务条款说明：\n\n" +
            "1. 扣款与续订：确认购买（或 7 天免费试用期结束）后，费用将从你的 Google Play 账户扣除。" +
            "除非在当前计费周期（或试用期）结束至少 24 小时前关闭自动续订，订阅将按所选方案" +
            "（周度 / 月度 / 年度）价格自动续期。\n" +
            "2. 管理与取消：购买后可随时前往 Google Play 的“付款和订阅”管理或取消自动续订；" +
            "若在免费试用期内购买正式订阅，未使用的免费试用时长将自动失效。\n" +
            "3. 永久买断：永久 Pro 为一次性非消耗型内购，不自动续订。\n" +
            "4. 服务条款：PeelPage 适用 Google Play 服务条款。"
    "ja" ->
        "Google Play 自動更新サブスクリプションと利用規約：\n\n" +
            "1. 課金と自動更新：購入確定時（または7日間無料トライアル終了時）に Google Play アカウントへ課金されます。" +
            "現在の期間終了の24時間前までに自動更新をオフにしない限り、選択したプラン（週額・月額・年額）の料金で自動更新されます。\n" +
            "2. 管理と解約：購入後は Google Play の「お支払いと定期購入」からいつでも管理・解約できます。\n" +
            "3. 買い切りプラン：永久Proは1回限りの購入で自動更新されません。\n" +
            "4. 利用規約：Google Play 利用規約が適用されます。"
    "ko" ->
        "Google Play 자동 갱신 구독 및 이용약관 안내:\n\n" +
            "1. 결제 및 자동 갱신: 구매 확정 시(또는 7일 무료 체험 종료 시) Google Play 계정으로 요금이 청구됩니다. " +
            "현재 구독 기간이 끝나기 최소 24시간 전에 자동 갱신을 끄지 않으면 선택한 플랜(주간/월간/연간) 요금으로 자동 갱신됩니다.\n" +
            "2. 관리 및 해지: 구매 후 Google Play의 ‘결제 및 정기 결제’에서 언제든지 구독을 관리하거나 해지할 수 있습니다.\n" +
            "3. 평생 이용권: 평생 Pro는 일회성 결제로 자동 갱신되지 않습니다.\n" +
            "4. 이용약관: Google Play 서비스 약관이 적용됩니다."
    "de" ->
        "Google Play-Abonnementbedingungen & Nutzungsbedingungen:\n\n" +
            "1. Abrechnung & Verlängerung: Die Zahlung wird bei Kaufbestätigung (bzw. nach Ende des 7-tägigen Gratiszeitraums) " +
            "über dein Google Play-Konto abgerechnet. Abonnements verlängern sich automatisch zum Preis des gewählten Tarifs " +
            "(wöchentlich, monatlich oder jährlich), sofern die automatische Verlängerung nicht mindestens 24 Stunden vor Ablauf deaktiviert wird.\n" +
            "2. Verwaltung & Kündigung: Du kannst dein Abonnement jederzeit in deinen Google Play-Abonnements verwalten oder kündigen.\n" +
            "3. Einmalkauf: Lifetime Pro ist ein einmaliger Kauf ohne automatische Verlängerung.\n" +
            "4. Nutzungsbedingungen: Es gelten die Google Play-Nutzungsbedingungen."
    "fr" ->
        "Conditions d’abonnement et d’utilisation Google Play :\n\n" +
            "1. Facturation et renouvellement : Le paiement est débité sur votre compte Google Play à la confirmation de l’achat " +
            "(ou à la fin de l’essai gratuit de 7 jours). L’abonnement se renouvelle automatiquement au tarif choisi " +
            "(hebdomadaire, mensuel ou annuel), sauf désactivation au moins 24 heures avant la fin de la période en cours.\n" +
            "2. Gestion et résiliation : Gérez ou annulez votre abonnement à tout moment dans vos abonnements Google Play.\n" +
            "3. Achat unique : Pro à vie est un achat unique sans renouvellement automatique.\n" +
            "4. Conditions : Soumis aux conditions d’utilisation de Google Play."
    "es" ->
        "Términos de suscripción y servicio de Google Play:\n\n" +
            "1. Facturación y renovación: El pago se cargará a tu cuenta de Google Play al confirmar la compra " +
            "(o al finalizar la prueba gratuita de 7 días). La suscripción se renueva automáticamente al precio del plan elegido " +
            "(semanal, mensual o anual) a menos que se desactive al menos 24 horas antes del final del periodo actual.\n" +
            "2. Gestión y cancelación: Puedes gestionar o cancelar tu suscripción en cualquier momento desde tus suscripciones de Google Play.\n" +
            "3. Pago único: Pro de por vida es una compra única sin renovación automática.\n" +
            "4. Condiciones: Sujeto a las Condiciones de Servicio de Google Play."
    else ->
        "Google Play Subscription Terms & Conditions:\n\n" +
            "1. Billing & Auto-Renewal: Payment is charged to your Google Play account at confirmation of purchase " +
            "(or after the 7-day free trial ends). Subscriptions automatically renew at the selected plan price " +
            "(Weekly, Monthly, or Yearly) unless auto-renew is turned off at least 24 hours before the end of the current billing period.\n" +
            "2. Manage & Cancel: You can manage or cancel auto-renewal anytime in your Google Play Subscriptions settings after purchase. " +
            "Any unused portion of a free trial period is forfeited when purchasing a subscription.\n" +
            "3. Lifetime Plan: Lifetime Pro is a one-time non-consumable purchase and does not auto-renew.\n" +
            "4. Terms: PeelPage is governed by the Google Play Terms of Service."
}
