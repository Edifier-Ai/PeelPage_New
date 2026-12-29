package com.peelpage.penguinjournal.feature.penguin

import android.content.Context
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.FeedFeedbackResult
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.supabase.FriendRecord
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseBlock
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinGrowthStage
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLevelProgress
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import com.peelpage.penguinjournal.core.domain.world.RoomDecorMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomLayoutHelper
import com.peelpage.penguinjournal.core.domain.world.RoomSlot
import com.peelpage.penguinjournal.core.domain.world.RoomWeather
import com.peelpage.penguinjournal.core.domain.world.WorldAtmosphere
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdOutcome
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdPlacement
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.max

private data class CottageFloatingFeedbackState(
    val text: String,
    val isGolden: Boolean,
    val isFeedNudge: Boolean = false
)

private val autoEquipGachaKeepsakeIds = listOf(
    "gacha_aurora_seal",
    "gacha_snow_globe",
    "gacha_polaroid_aurora",
    "gacha_star_lantern"
)

@Composable
fun PenguinRoomScreen(
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    requestedSheet: String?,
    onConsumeRequestedSheet: () -> Unit,
    callbacks: PeelRootCallbacks,
    friendsTabContent: @Composable () -> Unit,
    onRequestShortfallSheet: (shortfall: Int) -> Unit,
    modifier: Modifier = Modifier
) {
    CompositionLocalProvider(
        LocalLanguageCode provides appState.languageCode,
        LocalQuietMode provides appState.penguinState.quietMode
    ) {
        PenguinRoomScreenContent(
            appStore = appStore,
            appState = appState,
            rewardedAdService = rewardedAdService,
            requestedSheet = requestedSheet,
            onConsumeRequestedSheet = onConsumeRequestedSheet,
            callbacks = callbacks,
            friendsTabContent = friendsTabContent,
            onRequestShortfallSheet = onRequestShortfallSheet,
            modifier = modifier
        )
    }
}

@Composable
private fun PenguinRoomScreenContent(
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    requestedSheet: String?,
    onConsumeRequestedSheet: () -> Unit,
    callbacks: PeelRootCallbacks,
    friendsTabContent: @Composable () -> Unit,
    onRequestShortfallSheet: (shortfall: Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val quietMode = appState.penguinState.quietMode
    val isInspection = LocalInspectionMode.current
    val reduceMotion = if (isInspection) false else PeelMotion.isSystemReduceMotionEnabled(context)
    val flightController = LocalFlightController.current
    val scope = rememberCoroutineScope()

    var showFeed by remember { mutableStateOf(false) }
    var showWardrobe by remember { mutableStateOf(false) }
    var showDecor by remember { mutableStateOf(false) }
    var showWorldMap by remember { mutableStateOf(false) }
    var showEvent by remember { mutableStateOf(false) }
    var showDoorHub by remember { mutableStateOf(false) }
    var doorHubInitialTab by remember { mutableStateOf(CottageDoorTab.MAILBOX) }
    var showProfileSheet by remember { mutableStateOf(false) }
    var visitingFriendSheet by remember { mutableStateOf<FriendRecord?>(null) }

    var lampBoost by remember { mutableStateOf(false) }
    var customSpeechLine by remember { mutableStateOf<String?>(null) }
    var speechResetJob by remember { mutableStateOf<Job?>(null) }
    var eatingAnimState by remember { mutableStateOf<PenguinAnimState?>(null) }
    var eatingResetJob by remember { mutableStateOf<Job?>(null) }
    var floatingFeedback by remember { mutableStateOf<CottageFloatingFeedbackState?>(null) }
    var feedbackResetJob by remember { mutableStateOf<Job?>(null) }
    var isInlineFeeding by remember { mutableStateOf(false) }
    var isWatchingFreeTreatAd by remember { mutableStateOf(false) }
    var adQuotaTick by remember { mutableIntStateOf(0) }
    var lastRubPetRewardAtMillis by remember { mutableLongStateOf(0L) }
    var hasPlayedEnergizedGreeting by remember { mutableStateOf(false) }
    var minuteRefreshTick by remember { mutableIntStateOf(0) }

    LaunchedEffect(quietMode) {
        SoundPlayer.isQuietMode = quietMode
        PeelHaptics.isQuietMode = quietMode
    }

    LaunchedEffect(Unit) {
        while (isActive) {
            delay(60_000L)
            minuteRefreshTick += 1
        }
    }

    LaunchedEffect(appState.isInitialized) {
        if (!appState.isInitialized || hasPlayedEnergizedGreeting) return@LaunchedEffect
        val shouldWave = !quietMode && !reduceMotion &&
            (appState.fullnessTier == PenguinFullnessTier.ENERGIZED ||
                appState.levelProgress.stage != PenguinGrowthStage.CHICK)
        if (shouldWave) {
            hasPlayedEnergizedGreeting = true
            eatingResetJob?.cancel()
            eatingAnimState = PenguinAnimState.WAVING
            eatingResetJob = scope.launch {
                delay(1300L)
                eatingAnimState = null
            }
        }
    }

    LaunchedEffect(appState.ownedItemQuantities, appState.profile.revenuecatAppUserId) {
        if (!isInspection) {
            autoEquipNewGachaKeepsakeIfNeeded(context, appStore, appState)
        }
    }

    LaunchedEffect(requestedSheet) {
        val target = requestedSheet?.trim()?.lowercase()
        if (target.isNullOrEmpty()) return@LaunchedEffect
        onConsumeRequestedSheet()
        when (target) {
            "feed" -> showFeed = true
            "wardrobe" -> showWardrobe = true
            "decor" -> showDecor = true
            "worldmap" -> showWorldMap = true
            "event" -> showEvent = true
            "door", "mailbox" -> {
                doorHubInitialTab = CottageDoorTab.MAILBOX
                showDoorHub = true
            }
            "friends" -> {
                doorHubInitialTab = CottageDoorTab.FRIENDS
                showDoorHub = true
            }
            "profile" -> showProfileSheet = true
        }
    }

    val nowMillis = remember(minuteRefreshTick, appState.penguinState.adventure, appState.seasonalEvent) {
        System.currentTimeMillis()
    }
    val currentMonthKey = remember(nowMillis) { DateKeys.month(DateKeys.day(nowMillis)) }
    val latestMoodStickerId = remember(appState.recordedEntries, appState.standaloneJarDrops) {
        resolveLatestMoodStickerId(appState)
    }
    val recentMonthMoodIds = remember(appState.recordedEntries, appState.standaloneJarDrops, currentMonthKey) {
        resolveRecentMonthMoodIds(appState, currentMonthKey)
    }
    val atmosphere = remember(latestMoodStickerId, nowMillis) {
        WorldAtmosphere.evaluate(nowMillis, latestMoodStickerId)
    }
    val visitingFriend = remember(appState.friendsSnapshot.friends) {
        appState.friendsSnapshot.friends.firstOrNull { it.receivedGreetingToday }
    }
    val hasActiveFestival = remember(appState.seasonalEvent, nowMillis) {
        appState.seasonalEvent.isActive(nowMillis)
    }
    val hasReadyPostcard = remember(appState.penguinState.adventure, nowMillis) {
        appState.penguinState.adventure?.let { AdventureEngine.isReadyToClaim(it, nowMillis) } == true
    }
    val activeSpeechLine = resolveActiveSpeechLine(
        customSpeechLine = customSpeechLine,
        appState = appState,
        atmosphere = atmosphere,
        lang = lang
    )
    val isAnyModalOpen = isAnyCottageSheetOpen(
        showWardrobe = showWardrobe,
        showDecor = showDecor,
        showWorldMap = showWorldMap,
        showEvent = showEvent,
        showDoorHub = showDoorHub,
        showProfileSheet = showProfileSheet,
        visitingFriendSheet = visitingFriendSheet
    )

    fun showTemporarySpeech(text: String, durationMillis: Long) {
        speechResetJob?.cancel()
        customSpeechLine = text
        speechResetJob = scope.launch {
            delay(durationMillis)
            customSpeechLine = null
        }
    }

    fun showFloatingPill(state: CottageFloatingFeedbackState, durationMillis: Long) {
        feedbackResetJob?.cancel()
        floatingFeedback = state
        feedbackResetJob = scope.launch {
            delay(durationMillis)
            floatingFeedback = null
        }
    }

    fun settlePettingAction() {
        scope.launch {
            val result = appStore.petPenguin()
            if (result.gainedXP > 0) {
                val pillKey = if (result.isEnergized) "penguin.pet.gainEnergized" else "penguin.pet.gainNormal"
                val pillText = L10n.format(pillKey, lang, result.gainedXP, result.countToday, result.maxDaily)
                showFloatingPill(
                    state = CottageFloatingFeedbackState(text = pillText, isGolden = result.isEnergized),
                    durationMillis = 1900L
                )
                when (appState.fullnessTier) {
                    PenguinFullnessTier.HUNGRY ->
                        showTemporarySpeech(L10n.text("cottage.speech.hungry", lang), 2800L)
                    PenguinFullnessTier.PECKISH ->
                        showTemporarySpeech(L10n.text("cottage.speech.peckishPetted", lang), 2800L)
                    PenguinFullnessTier.COZY, PenguinFullnessTier.ENERGIZED ->
                        showTemporarySpeech(L10n.text("cottage.speech.petted", lang), 2600L)
                }
            } else {
                val pillText = L10n.format("penguin.pet.capFeedNudge", lang, result.maxDaily, result.maxDaily)
                showFloatingPill(
                    state = CottageFloatingFeedbackState(
                        text = pillText,
                        isGolden = false,
                        isFeedNudge = !showFeed
                    ),
                    durationMillis = 2800L
                )
                val speechKey = if (appState.fullnessTier == PenguinFullnessTier.HUNGRY) {
                    "cottage.speech.hungry"
                } else {
                    "cottage.speech.petCapReached"
                }
                showTemporarySpeech(L10n.text(speechKey, lang), 2800L)
            }
        }
    }

    fun launchFeedingFlight(assetKey: String, sourceAnchor: String, result: FeedFeedbackResult) {
        val flightAsset = if (!isInspection && AssetBitmapCache.load(context, assetKey) != null) {
            assetKey
        } else {
            UIStickerAsset.BADGE_FISH_COIN.key
        }
        val onArrive: () -> Unit = {
            val wasAlreadyFull = result.hungerBefore >= 100
            val hungerDelta = max(0, result.hungerAfter - result.hungerBefore)
            val pillText = if (wasAlreadyFull) {
                L10n.format("penguin.feed.fullBellyGain", lang, result.affectionGain)
            } else {
                "+$hungerDelta ${L10n.text("penguin.hunger.short", lang)} · +${result.affectionGain} XP"
            }
            val energizedNow = PenguinCare.fullnessTier(result.hungerAfter) == PenguinFullnessTier.ENERGIZED
            eatingAnimState = PenguinAnimState.EATING
            showFloatingPill(
                state = CottageFloatingFeedbackState(text = pillText, isGolden = energizedNow),
                durationMillis = 2100L
            )
            showTemporarySpeech(L10n.text(result.lineKey, lang), 3200L)
            SoundPlayer.play(EditorSFX.SNACK_CRUNCH)
            PeelHaptics.celebrate(context)
            eatingResetJob?.cancel()
            eatingResetJob = scope.launch {
                delay(1900L)
                eatingAnimState = PenguinAnimState.HAPPY_BOUNCE
                SoundPlayer.play(EditorSFX.PENGUIN_CHIRP)
                delay(850L)
                eatingAnimState = null
            }
        }
        val canAnimateFlight = !quietMode &&
            flightController.anchorCenter(sourceAnchor) != null &&
            flightController.anchorCenter(FlightAnchorID.PENGUIN_MOUTH) != null
        if (canAnimateFlight) {
            flightController.launchSticker(
                assetKey = flightAsset,
                fromAnchor = sourceAnchor,
                toAnchor = FlightAnchorID.PENGUIN_MOUTH,
                sizeDp = 40.dp,
                onArrive = onArrive
            )
        } else {
            onArrive()
        }
    }

    fun handleFeedShopItem(item: ShopItem, sourceAnchor: String) {
        if (isInlineFeeding) return
        isInlineFeeding = true
        scope.launch {
            val result = appStore.feedSnackItem(item, lang)
            if (result != null) {
                launchFeedingFlight(item.assetKey, sourceAnchor, result)
            } else {
                val quote = appStore.quoteItem(item, 1)
                if (quote.block == ItemPurchaseBlock.PRO_REQUIRED) {
                    callbacks.onOpenPaywall()
                } else if (quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH || appState.fishBalance < quote.totalPrice) {
                    onRequestShortfallSheet(max(1, quote.totalPrice - appState.fishBalance))
                }
            }
            isInlineFeeding = false
        }
    }

    fun handleClaimFreeTreat(sourceAnchor: String) {
        if (isInlineFeeding || isWatchingFreeTreatAd) return
        isWatchingFreeTreatAd = true
        scope.launch {
            val outcome = rewardedAdService.presentOrBypass(
                userId = appState.profile.revenuecatAppUserId,
                placement = RewardedAdPlacement.DAILY_FREE_TREAT,
                isPro = appState.isPro
            )
            isWatchingFreeTreatAd = false
            adQuotaTick += 1
            if (outcome is RewardedAdOutcome.AdUnavailable) {
                callbacks.onShowToast(L10n.text("ad.unavailableShort", lang), null, null, null)
            } else if (outcome is RewardedAdOutcome.Rewarded) {
                val result = appStore.feedDailyFreeTreat(lang)
                launchFeedingFlight("stk_deco_coral_heart", sourceAnchor, result)
            }
        }
    }

    val safeTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas)
    ) {
        val isCompactWidth = maxWidth < 390.dp
        val isTabletWidth = maxWidth >= 600.dp
        val headerTopPadding = if (isTabletWidth) maxOf(38.dp, 48.dp - safeTop) else 6.dp
        val trayBlockH = if (showFeed) 244.dp else 136.dp
        val sceneH = maxOf(320.dp, maxHeight - trayBlockH + 24.dp)

        RoomSceneContent(
            layout = appState.penguinState.room,
            penguinState = appState.penguinState,
            fullnessTier = appState.fullnessTier,
            latestMoodStickerId = latestMoodStickerId,
            recentMonthMoodIds = recentMonthMoodIds,
            hasUnreadMail = appState.hasUnreadMail,
            visitingFriend = visitingFriend,
            isPreviewStage = false,
            isOccluded = isAnyModalOpen,
            topContentInset = safeTop + headerTopPadding + 122.dp,
            lampBoost = lampBoost,
            overrideAnimState = eatingAnimState,
            activeSpeechLine = activeSpeechLine,
            floatingPillText = floatingFeedback?.text,
            floatingPillIsGolden = floatingFeedback?.isGolden == true,
            floatingPillIsFeedNudge = floatingFeedback?.isFeedNudge == true && !showFeed,
            onTapFloatingPill = {
                if (floatingFeedback?.isFeedNudge == true && !showFeed) {
                    feedbackResetJob?.cancel()
                    floatingFeedback = null
                    showFeed = true
                }
            },
            onTapLamp = {
                lampBoost = !lampBoost
                showTemporarySpeech(L10n.text("cottage.speech.lampToggle", lang), 2600L)
            },
            onTapDoor = {
                doorHubInitialTab = CottageDoorTab.MAILBOX
                showDoorHub = true
            },
            onTapShelfJar = { callbacks.onOpenMoodJar(currentMonthKey) },
            onTapDesk = { callbacks.onOpenTodayCompose(null, null) },
            onTapVisitingFriend = { friend -> visitingFriendSheet = friend },
            onTapAdventurePenguin = { showWorldMap = true },
            onTapPenguin = { settlePettingAction() },
            onPetPenguinTick = {
                val now = System.currentTimeMillis()
                if (now - lastRubPetRewardAtMillis >= 1250L) {
                    lastRubPetRewardAtMillis = now
                    settlePettingAction()
                }
            },
            onDropPenguin = {
                showTemporarySpeech(L10n.text("cottage.speech.dropped", lang), 2400L)
            },
            timeTick = minuteRefreshTick,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .height(sceneH)
        )

        TopCottageHeaderBar(
            appState = appState,
            hasActiveFestival = hasActiveFestival && !showFeed,
            isCompactWidth = isCompactWidth,
            lang = lang,
            onOpenLedger = callbacks.onOpenLedger,
            onOpenProfile = { showProfileSheet = true },
            onOpenEvent = { showEvent = true },
            modifier = Modifier
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(top = headerTopPadding, start = if (isCompactWidth) 14.dp else 20.dp, end = if (isCompactWidth) 14.dp else 20.dp)
        )

        CottageBottomDockArea(
            showFeed = showFeed,
            appStore = appStore,
            appState = appState,
            rewardedAdService = rewardedAdService,
            adQuotaTick = adQuotaTick,
            isInlineFeeding = isInlineFeeding,
            isWatchingFreeTreatAd = isWatchingFreeTreatAd,
            hasReadyPostcard = hasReadyPostcard,
            lang = lang,
            onOpenFeed = { showFeed = true },
            onCloseFeed = { showFeed = false },
            onOpenWardrobe = { showWardrobe = true },
            onOpenDecor = { showDecor = true },
            onOpenWorldMap = { showWorldMap = true },
            onClaimFreeTreat = ::handleClaimFreeTreat,
            onFeedShopItem = ::handleFeedShopItem,
            onOpenPaywall = callbacks.onOpenPaywall,
            onRequestShortfallSheet = onRequestShortfallSheet,
            modifier = Modifier.align(Alignment.BottomCenter)
        )
    }

    CottageModalSheetsHost(
        appStore = appStore,
        appState = appState,
        callbacks = callbacks,
        friendsTabContent = friendsTabContent,
        hasActiveFestival = hasActiveFestival,
        showProfileSheet = showProfileSheet,
        showWardrobe = showWardrobe,
        showDecor = showDecor,
        showWorldMap = showWorldMap,
        showEvent = showEvent,
        showDoorHub = showDoorHub,
        doorHubInitialTab = doorHubInitialTab,
        visitingFriendSheet = visitingFriendSheet,
        onDismissProfile = { showProfileSheet = false },
        onOpenFeedFromProfile = { showFeed = true },
        onOpenWardrobe = { showWardrobe = true },
        onDismissWardrobe = { showWardrobe = false },
        onDismissDecor = { showDecor = false },
        onDismissWorldMap = { showWorldMap = false },
        onOpenEvent = { showEvent = true },
        onDismissEvent = { showEvent = false },
        onDismissDoorHub = { showDoorHub = false },
        onDismissVisitingFriend = { visitingFriendSheet = null }
    )
}

private fun isAnyCottageSheetOpen(
    showWardrobe: Boolean,
    showDecor: Boolean,
    showWorldMap: Boolean,
    showEvent: Boolean,
    showDoorHub: Boolean,
    showProfileSheet: Boolean,
    visitingFriendSheet: FriendRecord?
): Boolean {
    if (showWardrobe || showDecor || showWorldMap) return true
    if (showEvent || showDoorHub || showProfileSheet) return true
    return visitingFriendSheet != null
}

@Composable
private fun TopCottageHeaderBar(
    appState: PeelAppState,
    hasActiveFestival: Boolean,
    isCompactWidth: Boolean,
    lang: String,
    onOpenLedger: () -> Unit,
    onOpenProfile: () -> Unit,
    onOpenEvent: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val isAuroraWall = appState.penguinState.room.wallpaper == "decor_wallpaper_aurora"
    val useLightTitle = isAuroraWall || colors.isDark
    val titleColor = if (useLightTitle) Color(0xFFFAF2E6) else colors.ink
    val titleShadow = Shadow(
        color = if (useLightTitle) Color.Black.copy(alpha = 0.58f) else colors.paperCream.copy(alpha = 0.88f),
        offset = Offset(0f, 3f),
        blurRadius = if (useLightTitle) 14f else 10f
    )

    Column(
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(if (isCompactWidth) 6.dp else 10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(
                text = L10n.format("cottage.title", lang, appState.penguinDisplayName),
                style = PeelTypography.displayTitle.copy(shadow = titleShadow),
                color = titleColor,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .weight(1f)
                    .semantics { heading() }
            )
            FishChip(
                amount = appState.fishBalance,
                onClick = onOpenLedger
            )
        }

        CottageCompanionStatusCard(
            progress = appState.levelProgress,
            hunger = appState.effectiveHunger,
            tier = appState.fullnessTier,
            isCompactWidth = isCompactWidth,
            onOpenProfile = onOpenProfile
        )

        if (hasActiveFestival) {
            Row(modifier = Modifier.fillMaxWidth()) {
                Spacer(modifier = Modifier.weight(1f))
                FestivalLanternPill(
                    isCompactWidth = isCompactWidth,
                    label = L10n.text("world.cottage.event", lang),
                    onClick = onOpenEvent
                )
            }
        }
    }
}

@Composable
private fun FestivalLanternPill(
    isCompactWidth: Boolean,
    label: String,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable {
                PeelHaptics.soft(context, 0.55f)
                onClick()
            }
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.paperCream.copy(alpha = 0.95f))
                .border(1.dp, colors.fish.copy(alpha = 0.55f), CircleShape)
                .padding(
                    start = if (isCompactWidth) 7.dp else 8.dp,
                    end = if (isCompactWidth) 10.dp else 11.dp,
                    top = 5.dp,
                    bottom = 5.dp
                )
        ) {
            StickerArtwork(
                assetKey = "stk_ui_event_lantern",
                size = if (isCompactWidth) 20.dp else 22.dp
            )
            Text(
                text = label,
                style = PeelTypography.body(
                    sizeSp = if (isCompactWidth) 11.5f else 12f,
                    weight = FontWeight.Bold
                ),
                color = colors.ink,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun CottageBottomDockArea(
    showFeed: Boolean,
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    adQuotaTick: Int,
    isInlineFeeding: Boolean,
    isWatchingFreeTreatAd: Boolean,
    hasReadyPostcard: Boolean,
    lang: String,
    onOpenFeed: () -> Unit,
    onCloseFeed: () -> Unit,
    onOpenWardrobe: () -> Unit,
    onOpenDecor: () -> Unit,
    onOpenWorldMap: () -> Unit,
    onClaimFreeTreat: (String) -> Unit,
    onFeedShopItem: (ShopItem, String) -> Unit,
    onOpenPaywall: () -> Unit,
    onRequestShortfallSheet: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val quietMode = LocalQuietMode.current
    val colors = Palette.current
    val feedBadgeColor = resolveFeedCharmBadgeColor(
        tier = appState.fullnessTier,
        progress = appState.levelProgress,
        colors = colors
    )

    if (quietMode) {
        Box(modifier = modifier.fillMaxWidth()) {
            if (showFeed) {
                CottageInlineFeedDrawer(
                    appStore = appStore,
                    appState = appState,
                    rewardedAdService = rewardedAdService,
                    adQuotaTick = adQuotaTick,
                    isFeeding = isInlineFeeding,
                    isWatchingFreeTreatAd = isWatchingFreeTreatAd,
                    onClose = onCloseFeed,
                    onClaimFreeTreat = onClaimFreeTreat,
                    onFeedShopItem = onFeedShopItem,
                    onOpenPaywall = onOpenPaywall,
                    onRequestShortfallSheet = onRequestShortfallSheet
                )
            } else {
                BottomCharmApron(
                    feedBadgeColor = feedBadgeColor,
                    hasReadyPostcard = hasReadyPostcard,
                    lang = lang,
                    onOpenFeed = onOpenFeed,
                    onOpenWardrobe = onOpenWardrobe,
                    onOpenDecor = onOpenDecor,
                    onOpenWorldMap = onOpenWorldMap
                )
            }
        }
    } else {
        AnimatedContent(
            targetState = showFeed,
            transitionSpec = {
                (slideInVertically { it / 2 } + fadeIn()).togetherWith(slideOutVertically { it / 2 } + fadeOut())
            },
            label = "cottageBottomTray",
            modifier = modifier.fillMaxWidth()
        ) { feedOpen ->
            if (feedOpen) {
                CottageInlineFeedDrawer(
                    appStore = appStore,
                    appState = appState,
                    rewardedAdService = rewardedAdService,
                    adQuotaTick = adQuotaTick,
                    isFeeding = isInlineFeeding,
                    isWatchingFreeTreatAd = isWatchingFreeTreatAd,
                    onClose = onCloseFeed,
                    onClaimFreeTreat = onClaimFreeTreat,
                    onFeedShopItem = onFeedShopItem,
                    onOpenPaywall = onOpenPaywall,
                    onRequestShortfallSheet = onRequestShortfallSheet
                )
            } else {
                BottomCharmApron(
                    feedBadgeColor = feedBadgeColor,
                    hasReadyPostcard = hasReadyPostcard,
                    lang = lang,
                    onOpenFeed = onOpenFeed,
                    onOpenWardrobe = onOpenWardrobe,
                    onOpenDecor = onOpenDecor,
                    onOpenWorldMap = onOpenWorldMap
                )
            }
        }
    }
}

@Composable
private fun BottomCharmApron(
    feedBadgeColor: Color?,
    hasReadyPostcard: Boolean,
    lang: String,
    onOpenFeed: () -> Unit,
    onOpenWardrobe: () -> Unit,
    onOpenDecor: () -> Unit,
    onOpenWorldMap: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val outerShape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp)
    val trayShape = RoundedCornerShape(24.dp)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .shadow(10.dp, outerShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(outerShape)
            .background(colors.canvas)
    ) {
        PaperGrainOverlay(opacity = 0.04f, seed = 61L, modifier = Modifier.matchParentSize())

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp)
                .clip(trayShape)
                .background(colors.butterSoft.copy(alpha = 0.58f))
                .border(1.dp, colors.stitchLine.copy(alpha = 0.5f), trayShape)
        ) {
            PaperGrainOverlay(opacity = 0.045f, seed = 57L, modifier = Modifier.matchParentSize())

            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 12.dp)
            ) {
                CottageCharmButton(
                    assetKey = "stk_ui_feed_bowl",
                    title = L10n.text("cottage.charm.feed", lang),
                    badgeColor = feedBadgeColor,
                    anchorId = "cottage.feedCharm",
                    onClick = onOpenFeed,
                    modifier = Modifier.weight(1f)
                )
                CottageCharmButton(
                    assetKey = "stk_ui_dress_scarf",
                    title = L10n.text("cottage.charm.dressUp", lang),
                    badgeColor = null,
                    anchorId = null,
                    onClick = onOpenWardrobe,
                    modifier = Modifier.weight(1f)
                )
                CottageCharmButton(
                    assetKey = "stk_ui_decor_chair",
                    title = L10n.text("cottage.charm.decorate", lang),
                    badgeColor = null,
                    anchorId = null,
                    onClick = onOpenDecor,
                    modifier = Modifier.weight(1f)
                )
                CottageCharmButton(
                    assetKey = "stk_ui_world_map",
                    title = L10n.text("cottage.charm.worldMap", lang),
                    badgeColor = if (hasReadyPostcard) colors.fish else null,
                    anchorId = null,
                    onClick = onOpenWorldMap,
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Composable
private fun CottageCharmButton(
    assetKey: String,
    title: String,
    badgeColor: Color?,
    anchorId: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val flight = LocalFlightController.current

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 82.dp)
            .then(if (anchorId != null) Modifier.flightAnchor(anchorId, flight) else Modifier)
            .clip(RoundedCornerShape(16.dp))
            .semantics {
                role = Role.Button
                contentDescription = title
            }
            .clickable {
                PeelHaptics.soft(context, 0.65f)
                onClick()
            }
            .padding(vertical = 2.dp)
    ) {
        Box(modifier = Modifier.size(56.dp)) {
            StickerArtwork(
                assetKey = assetKey,
                size = 56.dp
            )
            if (badgeColor != null) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .offset(x = 2.dp, y = (-1).dp)
                        .size(11.dp)
                        .clip(CircleShape)
                        .background(badgeColor)
                        .border(1.8.dp, colors.paperCream, CircleShape)
                )
            }
        }

        Text(
            text = title,
            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun CottageModalSheetsHost(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    friendsTabContent: @Composable () -> Unit,
    hasActiveFestival: Boolean,
    showProfileSheet: Boolean,
    showWardrobe: Boolean,
    showDecor: Boolean,
    showWorldMap: Boolean,
    showEvent: Boolean,
    showDoorHub: Boolean,
    doorHubInitialTab: CottageDoorTab,
    visitingFriendSheet: FriendRecord?,
    onDismissProfile: () -> Unit,
    onOpenFeedFromProfile: () -> Unit,
    onOpenWardrobe: () -> Unit,
    onDismissWardrobe: () -> Unit,
    onDismissDecor: () -> Unit,
    onDismissWorldMap: () -> Unit,
    onOpenEvent: () -> Unit,
    onDismissEvent: () -> Unit,
    onDismissDoorHub: () -> Unit,
    onDismissVisitingFriend: () -> Unit
) {
    if (showProfileSheet) {
        PenguinCottageProfileSheet(
            appStore = appStore,
            appState = appState,
            hasActiveFestival = hasActiveFestival,
            callbacks = callbacks,
            onOpenFeed = onOpenFeedFromProfile,
            onOpenWardrobe = onOpenWardrobe,
            onOpenEvent = onOpenEvent,
            onDismiss = onDismissProfile
        )
    }

    if (showWardrobe) {
        PenguinWardrobeSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismissWardrobe
        )
    }

    if (showDecor) {
        RoomDecorSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismissDecor
        )
    }

    if (showWorldMap) {
        WorldMapSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismissWorldMap
        )
    }

    if (showEvent) {
        SeasonalEventSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismissEvent
        )
    }

    if (showDoorHub) {
        CottageDoorHubSheet(
            initialTab = doorHubInitialTab,
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            friendsTabContent = friendsTabContent,
            onDismiss = onDismissDoorHub
        )
    }

    if (visitingFriendSheet != null) {
        FriendCottageVisitSheet(
            friend = visitingFriendSheet,
            appState = appState,
            onDismiss = onDismissVisitingFriend
        )
    }
}

private fun resolveFeedCharmBadgeColor(
    tier: PenguinFullnessTier,
    progress: PenguinLevelProgress,
    colors: PeelColors
): Color? = when {
    tier == PenguinFullnessTier.HUNGRY -> colors.coral
    progress.isCloseToLevelUp -> colors.lavender
    tier == PenguinFullnessTier.PECKISH -> colors.fish
    else -> null
}

private fun resolveLatestMoodStickerId(appState: PeelAppState): String? {
    val latestEntry = appState.recordedEntries.maxByOrNull { it.updatedAtEpochMillis }
    val latestDrop = appState.standaloneJarDrops.maxByOrNull { it.createdAtEpochMillis }
    val raw = when {
        latestEntry != null && latestDrop != null ->
            if (latestDrop.createdAtEpochMillis > latestEntry.updatedAtEpochMillis) {
                latestDrop.stickerId
            } else {
                latestEntry.moodStickerId
            }
        latestEntry != null -> latestEntry.moodStickerId
        latestDrop != null -> latestDrop.stickerId
        else -> null
    }
    return raw?.takeIf { it.isNotBlank() }
}

private fun resolveRecentMonthMoodIds(
    appState: PeelAppState,
    currentMonthKey: String
): List<String> {
    val standaloneIds = appState.standaloneJarDrops
        .filter { it.monthKey == currentMonthKey && it.stickerId.isNotBlank() }
        .sortedByDescending { it.createdAtEpochMillis }
        .map { it.stickerId }
    val entryIds = appState.recordedEntries
        .filter { DateKeys.month(it.entryDateKey) == currentMonthKey && it.moodStickerId.isNotBlank() }
        .sortedByDescending { it.updatedAtEpochMillis }
        .map { it.moodStickerId }
    return standaloneIds + entryIds
}

private fun resolveActiveSpeechLine(
    customSpeechLine: String?,
    appState: PeelAppState,
    atmosphere: WorldAtmosphere,
    lang: String
): String {
    if (!customSpeechLine.isNullOrBlank()) return customSpeechLine
    val adventure = appState.penguinState.adventure
    if (adventure != null && !adventure.claimed) {
        return L10n.text("cottage.speech.adventure", lang)
    }
    return when (appState.fullnessTier) {
        PenguinFullnessTier.HUNGRY -> L10n.text("cottage.speech.hungry", lang)
        PenguinFullnessTier.PECKISH -> L10n.text("cottage.speech.peckish", lang)
        PenguinFullnessTier.ENERGIZED -> {
            val key = if (appState.levelProgress.isCloseToLevelUp) {
                "cottage.speech.nearLevelUp"
            } else {
                "cottage.speech.energized"
            }
            L10n.text(key, lang)
        }
        PenguinFullnessTier.COZY -> resolveCozySpeechLine(appState.levelProgress, atmosphere, lang)
    }
}

private fun resolveCozySpeechLine(
    progress: PenguinLevelProgress,
    atmosphere: WorldAtmosphere,
    lang: String
): String {
    if (progress.isCloseToLevelUp) {
        return L10n.text("cottage.speech.nearLevelUp", lang)
    }
    if (progress.stage == PenguinGrowthStage.EXPLORER) {
        return L10n.text("cottage.speech.stageExplorer", lang)
    }
    if (progress.stage == PenguinGrowthStage.JUNIOR && atmosphere.dayPhase == DayPhase.AFTERNOON) {
        return L10n.text("cottage.speech.stageJunior", lang)
    }
    val key = when (atmosphere.weather) {
        RoomWeather.AURORA -> "cottage.speech.aurora"
        RoomWeather.SNOW -> "cottage.speech.snow"
        RoomWeather.CLEAR, RoomWeather.SUNBEAMS, RoomWeather.SPARKLES -> when (atmosphere.dayPhase) {
            DayPhase.NIGHT -> "cottage.speech.aurora"
            DayPhase.EVENING -> "cottage.speech.evening"
            DayPhase.DAWN -> "cottage.speech.dawn"
            DayPhase.MORNING, DayPhase.AFTERNOON -> "cottage.speech.morning"
        }
    }
    return L10n.text(key, lang)
}

private suspend fun autoEquipNewGachaKeepsakeIfNeeded(
    context: Context,
    appStore: PeelAppStore,
    appState: PeelAppState
) {
    val dynamicKeepsakeIds = appState.shopItems.mapNotNull { item ->
        val slot = RoomDecorMetadata.parse(item.metadataJSON)?.slot
        if (slot == RoomSlot.KEEPSAKE.rawValue) item.id else null
    }
    val candidateIds = (autoEquipGachaKeepsakeIds + dynamicKeepsakeIds).distinct()
    val ownedKeepsakes = candidateIds.filter { (appState.ownedItemQuantities[it] ?: 0) > 0 }
    if (ownedKeepsakes.isEmpty()) return

    val uid = appState.profile.revenuecatAppUserId.trim()
    val seenKey = if (uid.isEmpty()) "peel.cottage.seenKeepsakeIDs" else "peel.cottage.seenKeepsakeIDs.$uid"
    val prefs = context.applicationContext.getSharedPreferences("peel.cottage.prefs", Context.MODE_PRIVATE)
    val seen = prefs.getStringSet(seenKey, emptySet())?.toSet().orEmpty()
    val newlyWon = ownedKeepsakes.filter { !seen.contains(it) }
    if (newlyWon.isEmpty()) return

    prefs.edit().putStringSet(seenKey, HashSet(seen + newlyWon)).apply()
    val equippedKeepsake = RoomLayoutHelper.equippedItem(appState.penguinState.room, RoomSlot.KEEPSAKE)
    if (equippedKeepsake.isBlank()) {
        appStore.equipRoomDecor(RoomSlot.KEEPSAKE, newlyWon.first())
    }
}
