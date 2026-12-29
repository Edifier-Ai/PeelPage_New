package com.peelpage.penguinjournal.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.core.content.pm.PackageInfoCompat
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.view.inputmethod.InputMethodManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelDockTab
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.AppToastBanner
import com.peelpage.penguinjournal.core.designsystem.component.AppToastData
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.PeelFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.PeelFlightOverlay
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
import com.peelpage.penguinjournal.core.platform.ads.ShownAdMetadata
import com.peelpage.penguinjournal.core.platform.ads.TopOnInterstitialAdManager
import com.peelpage.penguinjournal.core.platform.ads.UmpConsentManager
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.auth.GoogleAccountSignInManager
import com.peelpage.penguinjournal.core.platform.auth.GoogleSignInOutcome
import com.peelpage.penguinjournal.core.platform.billing.BillingClientWrapper
import com.peelpage.penguinjournal.core.platform.billing.BillingRestoreStatus
import com.peelpage.penguinjournal.feature.calendar.CalendarScreen
import com.peelpage.penguinjournal.feature.calendar.ReportSheet
import com.peelpage.penguinjournal.feature.calendar.StickerJarSheet
import com.peelpage.penguinjournal.feature.journal.EditorScreen
import com.peelpage.penguinjournal.feature.journal.ExportSheet
import com.peelpage.penguinjournal.feature.journal.JournalHomeScreen
import com.peelpage.penguinjournal.feature.journal.QuickCheckInSheet
import com.peelpage.penguinjournal.feature.journal.ReadingModeDialog
import com.peelpage.penguinjournal.feature.journal.ShareCardSheet
import com.peelpage.penguinjournal.feature.market.FishLedgerSheet
import com.peelpage.penguinjournal.feature.market.FishShortfallReplenishSheet
import com.peelpage.penguinjournal.feature.market.PaywallSheet
import com.peelpage.penguinjournal.feature.market.QuestSheet
import com.peelpage.penguinjournal.feature.market.ShopScreen
import com.peelpage.penguinjournal.feature.penguin.PenguinLevelUpGiftSheet
import com.peelpage.penguinjournal.feature.penguin.PenguinReturnLetterSheet
import com.peelpage.penguinjournal.feature.penguin.PenguinRoomScreen
import com.peelpage.penguinjournal.feature.social.FriendsTabContent
import com.peelpage.penguinjournal.feature.social.SettingsSheet
import com.peelpage.penguinjournal.navigation.PeelDeepLink
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.max

private data class OpenEditorRequest(
    val entryId: String,
    val initialStickerKey: String? = null,
    val initialPromptTitle: String? = null
)

private sealed interface RootModalRoute {
    data class QuickCheckIn(val pureJarDropOnly: Boolean) : RootModalRoute
    data class Paywall(val initialWinback: Boolean = false) : RootModalRoute
    data object Ledger : RootModalRoute
    data object Settings : RootModalRoute
    data object Quests : RootModalRoute
    data class ShopModal(val initialTab: String?) : RootModalRoute
    data class MoodJar(val monthKey: String) : RootModalRoute
    data class Report(val initialMonthKey: String) : RootModalRoute
    data class Shortfall(val shortfall: Int) : RootModalRoute
    data class ReadingMode(val folderId: String?) : RootModalRoute
    data class Export(val singleEntryId: String?) : RootModalRoute
    data class ShareCard(
        val kind: ShareCardKind,
        val entryId: String?,
        val monthKey: String?
    ) : RootModalRoute
    data class ReturnLetter(val daysAway: Int) : RootModalRoute
    data class LevelUpGift(val level: Int) : RootModalRoute
}

@Composable
fun RootScreen(
    appStore: PeelAppStore,
    appState: PeelAppState,
    billingWrapper: BillingClientWrapper,
    rewardedAdService: RewardedAdService,
    pendingDeepLink: PeelDeepLink?,
    onConsumeDeepLink: () -> Unit,
    modifier: Modifier = Modifier,
    interstitialAdManager: TopOnInterstitialAdManager? = null,
    umpConsentManager: UmpConsentManager? = null,
    googleSignInManager: GoogleAccountSignInManager? = null,
    lastShownAdProvider: (() -> ShownAdMetadata?)? = null
) {
    val context = LocalContext.current
    val rootView = LocalView.current
    val rootFocusManager = LocalFocusManager.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val quietMode = LocalQuietMode.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val analytics = remember(context) { AnalyticsService(context) }

    val flightController = remember { PeelFlightController() }

    var activeTab by rememberSaveable { mutableStateOf(PeelDockTab.JOURNAL) }
    var showComposeMenu by remember { mutableStateOf(false) }
    var openEditorRequest by remember { mutableStateOf<OpenEditorRequest?>(null) }
    var activeRootModal by remember { mutableStateOf<RootModalRoute?>(null) }
    var queuedRootModal by remember { mutableStateOf<RootModalRoute?>(null) }
    var requestedCottageSheet by remember { mutableStateOf<String?>(null) }
    var shopInitialTab by remember { mutableStateOf<String?>(null) }
    var shopHighlightItemId by remember { mutableStateOf<String?>(null) }

    var activeToast by remember { mutableStateOf<AppToastData?>(null) }
    var queuedPassiveToast by remember { mutableStateOf<AppToastData?>(null) }
    var checkInDropsAtOpen by remember { mutableIntStateOf(0) }
    var checkInEntriesAtOpen by remember { mutableIntStateOf(0) }
    val isPrivacyOptionsRequired by (
        umpConsentManager?.isPrivacyOptionsRequired?.collectAsState()
            ?: remember { mutableStateOf(false) }
        )

    val isModalBlocking = !appState.isInitialized || appState.needsOnboarding || appState.isLocked
    val imeBottomPx = WindowInsets.ime.getBottom(density)
    val isKeyboardVisible = imeBottomPx > with(density) { 100.dp.toPx() }

    fun dismissCurrentModalAndQueueNext() {
        val closingModal = activeRootModal
        val next = queuedRootModal
        queuedRootModal = null
        activeRootModal = next
        if (next != null || closingModal == null) return
        val scenario = when (closingModal) {
            is RootModalRoute.QuickCheckIn ->
                if (appState.standaloneJarDrops.size > checkInDropsAtOpen ||
                    appState.recordedEntries.size > checkInEntriesAtOpen
                ) {
                    "quick_checkin_complete"
                } else {
                    null
                }
            is RootModalRoute.Report -> "report_close"
            is RootModalRoute.ReadingMode -> "reading_mode_close"
            RootModalRoute.Quests -> "quests_close"
            is RootModalRoute.MoodJar -> "mood_jar_close"
            else -> null
        }
        if (scenario != null) {
            interstitialAdManager?.showIfReady(scenario = scenario, isPro = appState.isPro)
        }
    }

    fun requestRootModal(target: RootModalRoute) {
        if (isModalBlocking) return
        showComposeMenu = false
        if (activeRootModal == target) return
        if (target is RootModalRoute.QuickCheckIn) {
            checkInDropsAtOpen = appState.standaloneJarDrops.size
            checkInEntriesAtOpen = appState.recordedEntries.size
        }
        if (activeRootModal != null) {
            queuedRootModal = target
            activeRootModal = null
        } else {
            activeRootModal = target
        }
    }

    fun enqueueToast(
        message: String,
        stickerAsset: String?,
        actionLabel: String?,
        onAction: (() -> Unit)?
    ) {
        if (appState.isLocked) return
        val incoming = AppToastData(
            message = message,
            stickerAsset = stickerAsset,
            actionLabel = actionLabel,
            durationMillis = if (actionLabel != null) 3800L else 2200L,
            onAction = onAction
        )
        val current = activeToast
        if (current != null && current.actionLabel != null && incoming.actionLabel == null) {
            queuedPassiveToast = incoming
        } else {
            activeToast = incoming
        }
    }

    fun openComposeDraft(
        folderId: String? = null,
        initialStickerKey: String? = null,
        initialPromptTitle: String? = null
    ) {
        showComposeMenu = false
        activeToast = null
        queuedPassiveToast = null
        scope.launch {
            val draft = appStore.createOrReuseTodayDraft(
                folderId = folderId,
                initialStickerKey = initialStickerKey,
                initialPromptTitle = initialPromptTitle
            )
            openEditorRequest = OpenEditorRequest(
                entryId = draft.id,
                initialStickerKey = initialStickerKey,
                initialPromptTitle = initialPromptTitle
            )
        }
    }

    LaunchedEffect(appState.isInitialized, appState.needsOnboarding, activeTab) {
        if (!appState.isInitialized) return@LaunchedEffect
        val optedOut = appState.analyticsOptOut
        if (appState.needsOnboarding) {
            analytics.trackScreen("onboarding", "OnboardingOverlay", optedOut)
            return@LaunchedEffect
        }
        when (activeTab) {
            PeelDockTab.JOURNAL -> analytics.trackScreen("journal_home", "JournalHomeScreen", optedOut)
            PeelDockTab.CALENDAR -> analytics.trackScreen("calendar", "CalendarScreen", optedOut)
            PeelDockTab.PENGUIN -> analytics.trackScreen("penguin_room", "PenguinRoomScreen", optedOut)
            PeelDockTab.SHELF -> analytics.trackScreen("market", "ShopScreen", optedOut)
        }
    }

    LaunchedEffect(openEditorRequest?.entryId) {
        if (openEditorRequest != null) {
            analytics.trackScreen("editor", "EditorScreen", appState.analyticsOptOut)
        }
    }

    LaunchedEffect(activeRootModal) {
        val modal = activeRootModal ?: return@LaunchedEffect
        val optedOut = appState.analyticsOptOut
        when (modal) {
            is RootModalRoute.QuickCheckIn -> analytics.trackScreen("quick_checkin", "QuickCheckInSheet", optedOut)
            is RootModalRoute.Paywall -> analytics.trackScreen("paywall", "PaywallSheet", optedOut)
            RootModalRoute.Ledger -> analytics.trackScreen("fish_ledger", "FishLedgerSheet", optedOut)
            RootModalRoute.Settings -> analytics.trackScreen("settings", "SettingsSheet", optedOut)
            RootModalRoute.Quests -> analytics.trackScreen("quests", "QuestSheet", optedOut)
            is RootModalRoute.ShopModal -> analytics.trackScreen("market_sheet", "ShopScreen", optedOut)
            is RootModalRoute.MoodJar -> analytics.trackScreen("mood_jar", "StickerJarSheet", optedOut)
            is RootModalRoute.Report -> analytics.trackScreen("report", "ReportSheet", optedOut)
            is RootModalRoute.Shortfall -> analytics.trackScreen("fish_shortfall", "FishShortfallReplenishSheet", optedOut)
            is RootModalRoute.ReadingMode -> analytics.trackScreen("reading_mode", "ReadingModeDialog", optedOut)
            is RootModalRoute.Export -> analytics.trackScreen("export", "ExportSheet", optedOut)
            is RootModalRoute.ShareCard -> analytics.trackScreen("share_card", "ShareCardSheet", optedOut)
            is RootModalRoute.ReturnLetter -> analytics.trackScreen("return_letter", "PenguinReturnLetterSheet", optedOut)
            is RootModalRoute.LevelUpGift -> analytics.trackScreen("level_up_gift", "PenguinLevelUpGiftSheet", optedOut)
        }
    }

    LaunchedEffect(activeToast?.id) {
        val current = activeToast ?: return@LaunchedEffect
        delay(current.durationMillis)
        if (activeToast?.id == current.id) {
            val next = queuedPassiveToast
            queuedPassiveToast = null
            activeToast = next
        }
    }

    LaunchedEffect(activeRootModal, queuedRootModal, isModalBlocking) {
        if (!isModalBlocking && activeRootModal == null && queuedRootModal != null) {
            delay(40L)
            val next = queuedRootModal
            queuedRootModal = null
            activeRootModal = next
        }
    }

    LaunchedEffect(appState.isLocked) {
        if (appState.isLocked) {
            showComposeMenu = false
            openEditorRequest = null
            activeRootModal = null
            queuedRootModal = null
            activeToast = null
            queuedPassiveToast = null
            SoundPlayer.stopAmbient()
        }
    }

    LaunchedEffect(
        isModalBlocking,
        openEditorRequest,
        activeRootModal,
        queuedRootModal,
        pendingDeepLink,
        appState.pendingReturnLetterDays,
        appState.unclaimedLevelUpGifts
    ) {
        if (isModalBlocking || openEditorRequest != null || activeRootModal != null || queuedRootModal != null) {
            return@LaunchedEffect
        }
        if (pendingDeepLink != null) return@LaunchedEffect

        val returnDays = appState.pendingReturnLetterDays
        if (returnDays != null) {
            activeRootModal = RootModalRoute.ReturnLetter(returnDays)
            return@LaunchedEffect
        }
        val nextGiftLevel = appState.unclaimedLevelUpGifts.minOrNull()
        if (nextGiftLevel != null) {
            activeRootModal = RootModalRoute.LevelUpGift(nextGiftLevel)
        }
    }

    LaunchedEffect(pendingDeepLink, isModalBlocking) {
        val link = pendingDeepLink ?: return@LaunchedEffect
        if (isModalBlocking) return@LaunchedEffect
        val currentMonthKey = DateKeys.month(DateKeys.day(System.currentTimeMillis()))

        when (link) {
            is PeelDeepLink.Tab -> {
                showComposeMenu = false
                openEditorRequest = null
                activeRootModal = null
                activeTab = link.tab
            }
            PeelDeepLink.Compose -> {
                showComposeMenu = false
                activeRootModal = null
                activeTab = PeelDockTab.JOURNAL
                openComposeDraft()
            }
            PeelDeepLink.OpenToday -> {
                showComposeMenu = false
                activeRootModal = null
                val todayKey = DateKeys.day(System.currentTimeMillis())
                val todayEntries = appState.entries
                    .filter { !it.isDeletedSoft && it.entryDateKey == todayKey }
                    .sortedByDescending { it.updatedAtEpochMillis }
                val targetEntry = todayEntries.firstOrNull {
                    it.isRecorded(appState.attachmentsByEntry[it.id]?.size ?: 0)
                } ?: todayEntries.firstOrNull {
                    it.hasContent(appState.attachmentsByEntry[it.id]?.size ?: 0)
                }
                val hasTodayDrop = appState.standaloneJarDrops.any { it.dayKey == todayKey }
                when {
                    targetEntry != null -> {
                        activeTab = PeelDockTab.JOURNAL
                        openEditorRequest = OpenEditorRequest(entryId = targetEntry.id)
                    }
                    hasTodayDrop -> {
                        openEditorRequest = null
                        activeTab = PeelDockTab.CALENDAR
                        requestRootModal(RootModalRoute.MoodJar(DateKeys.month(todayKey)))
                    }
                    else -> {
                        activeTab = PeelDockTab.JOURNAL
                        openComposeDraft()
                    }
                }
            }
            PeelDeepLink.Paywall -> requestRootModal(RootModalRoute.Paywall(initialWinback = false))
            PeelDeepLink.PaywallWinback -> requestRootModal(RootModalRoute.Paywall(initialWinback = true))
            PeelDeepLink.Ledger -> requestRootModal(RootModalRoute.Ledger)
            PeelDeepLink.QuickCheckIn -> requestRootModal(RootModalRoute.QuickCheckIn(false))
            PeelDeepLink.Settings -> requestRootModal(RootModalRoute.Settings)
            PeelDeepLink.MoodJar -> {
                openEditorRequest = null
                activeTab = PeelDockTab.CALENDAR
                requestRootModal(RootModalRoute.MoodJar(currentMonthKey))
            }
            PeelDeepLink.Report -> {
                openEditorRequest = null
                activeTab = PeelDockTab.CALENDAR
                requestRootModal(RootModalRoute.Report(currentMonthKey))
            }
            PeelDeepLink.Quests -> {
                openEditorRequest = null
                activeTab = PeelDockTab.SHELF
                requestRootModal(RootModalRoute.Quests)
            }
            is PeelDeepLink.ShopTab -> {
                showComposeMenu = false
                openEditorRequest = null
                activeRootModal = null
                shopInitialTab = link.tabName
                activeTab = PeelDockTab.SHELF
            }
            is PeelDeepLink.ShopItemDetail -> {
                showComposeMenu = false
                openEditorRequest = null
                activeRootModal = null
                shopHighlightItemId = link.itemId
                activeTab = PeelDockTab.SHELF
            }
            is PeelDeepLink.CottageSheet -> {
                showComposeMenu = false
                openEditorRequest = null
                activeRootModal = null
                activeTab = PeelDockTab.PENGUIN
                requestedCottageSheet = link.target
            }
        }
        onConsumeDeepLink()
    }

    val callbacks = remember(appStore, appState.languageCode, isModalBlocking) {
        PeelRootCallbacks(
            onSwitchTab = { targetTab ->
                showComposeMenu = false
                activeTab = targetTab
            },
            onOpenEditor = { entryId, stickerKey, promptTitle ->
                showComposeMenu = false
                activeToast = null
                queuedPassiveToast = null
                openEditorRequest = OpenEditorRequest(
                    entryId = entryId,
                    initialStickerKey = stickerKey,
                    initialPromptTitle = promptTitle
                )
            },
            onOpenTodayCompose = { folderId, stickerKey ->
                openComposeDraft(folderId = folderId, initialStickerKey = stickerKey)
            },
            onOpenQuickCheckIn = { pureJarDropOnly ->
                requestRootModal(RootModalRoute.QuickCheckIn(pureJarDropOnly))
            },
            onOpenPaywall = {
                requestRootModal(RootModalRoute.Paywall(initialWinback = false))
            },
            onOpenLedger = {
                requestRootModal(RootModalRoute.Ledger)
            },
            onOpenSettings = {
                requestRootModal(RootModalRoute.Settings)
            },
            onOpenQuests = {
                requestRootModal(RootModalRoute.Quests)
            },
            onOpenShop = { initialTab ->
                requestRootModal(RootModalRoute.ShopModal(initialTab))
            },
            onOpenShopItem = { itemId ->
                showComposeMenu = false
                activeRootModal = null
                shopHighlightItemId = itemId
                activeTab = PeelDockTab.SHELF
            },
            onRequestShortfallSheet = { shortfall ->
                requestRootModal(RootModalRoute.Shortfall(shortfall))
            },
            onOpenMoodJar = { monthKey ->
                val resolved = monthKey ?: DateKeys.month(DateKeys.day(System.currentTimeMillis()))
                requestRootModal(RootModalRoute.MoodJar(resolved))
            },
            onOpenReport = {
                val resolved = DateKeys.month(DateKeys.day(System.currentTimeMillis()))
                requestRootModal(RootModalRoute.Report(resolved))
            },
            onOpenCottageSheet = { sheetName ->
                activeTab = PeelDockTab.PENGUIN
                requestedCottageSheet = sheetName
            },
            onOpenShareCard = { kind, entryId, monthKey ->
                requestRootModal(RootModalRoute.ShareCard(kind, entryId, monthKey))
            },
            onOpenExportSheet = { singleEntryId ->
                requestRootModal(RootModalRoute.Export(singleEntryId))
            },
            onOpenReadingMode = { folderId ->
                requestRootModal(RootModalRoute.ReadingMode(folderId))
            },
            onShowToast = { message, stickerAsset, actionLabel, onAction ->
                enqueueToast(message, stickerAsset, actionLabel, onAction)
            }
        )
    }

    BackHandler(enabled = showComposeMenu) {
        showComposeMenu = false
    }

    CompositionLocalProvider(LocalFlightController provides flightController) {
        BoxWithConstraints(
            modifier = modifier
                .fillMaxSize()
                .background(colors.canvas)
        ) {
            val isTablet = maxWidth >= 600.dp
            val maxPageWidth = if (isTablet) 1080.dp else 720.dp
            val isMainContentBlocked = isModalBlocking || showComposeMenu

            PaperGrainOverlay(opacity = 0.04f, modifier = Modifier.matchParentSize())

            if (appState.isInitialized) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier
                        .fillMaxSize()
                        .then(
                            if (isMainContentBlocked) {
                                Modifier.clearAndSetSemantics {}
                            } else {
                                Modifier
                            }
                        )
                ) {
                    Box(
                        contentAlignment = Alignment.TopCenter,
                        modifier = Modifier
                            .weight(1f)
                            .widthIn(max = maxPageWidth)
                            .fillMaxWidth()
                    ) {
                        when (activeTab) {
                            PeelDockTab.JOURNAL -> JournalHomeScreen(
                                appStore = appStore,
                                appState = appState,
                                callbacks = callbacks,
                                modifier = Modifier.fillMaxSize()
                            )
                            PeelDockTab.CALENDAR -> CalendarScreen(
                                appStore = appStore,
                                appState = appState,
                                callbacks = callbacks,
                                modifier = Modifier.fillMaxSize()
                            )
                            PeelDockTab.PENGUIN -> PenguinRoomScreen(
                                appStore = appStore,
                                appState = appState,
                                rewardedAdService = rewardedAdService,
                                requestedSheet = requestedCottageSheet,
                                onConsumeRequestedSheet = { requestedCottageSheet = null },
                                callbacks = callbacks,
                                friendsTabContent = {
                                    FriendsTabContent(
                                        appStore = appStore,
                                        appState = appState,
                                        callbacks = callbacks
                                    )
                                },
                                onRequestShortfallSheet = { shortfall ->
                                    requestRootModal(RootModalRoute.Shortfall(shortfall))
                                },
                                modifier = Modifier.fillMaxSize()
                            )
                            PeelDockTab.SHELF -> ShopScreen(
                                appStore = appStore,
                                appState = appState,
                                isRootTab = true,
                                initialTabName = shopInitialTab,
                                highlightItemId = shopHighlightItemId,
                                callbacks = callbacks,
                                billingWrapper = billingWrapper,
                                modifier = Modifier.fillMaxSize()
                            )
                        }

                        if (isMainContentBlocked) {
                            Box(
                                modifier = Modifier
                                    .matchParentSize()
                                    .pointerInput(Unit) {
                                        awaitPointerEventScope {
                                            while (true) {
                                                awaitPointerEvent()
                                            }
                                        }
                                    }
                            )
                        }
                    }

                    AnimatedVisibility(
                        visible = !isModalBlocking && !isKeyboardVisible && openEditorRequest == null,
                        enter = slideInVertically(initialOffsetY = { it }) + fadeIn(),
                        exit = slideOutVertically(targetOffsetY = { it }) + fadeOut()
                    ) {
                        PeelBottomDock(
                            activeTab = activeTab,
                            showComposeMenu = showComposeMenu,
                            lang = lang,
                            quietMode = quietMode,
                            reduceMotion = reduceMotion,
                            flightController = flightController,
                            onSelectTab = { selectedTab ->
                                showComposeMenu = false
                                activeTab = selectedTab
                            },
                            onToggleComposeMenu = {
                                showComposeMenu = !showComposeMenu
                            },
                            modifier = Modifier
                                .widthIn(max = 560.dp)
                                .fillMaxWidth()
                        )
                    }
                }
            }

            val currentEditor = openEditorRequest
            if (currentEditor != null && !isModalBlocking) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .zIndex(25f)
                ) {
                    EditorScreen(
                        entryId = currentEditor.entryId,
                        initialStickerKey = currentEditor.initialStickerKey,
                        initialPromptTitle = currentEditor.initialPromptTitle,
                        appStore = appStore,
                        appState = appState,
                        callbacks = callbacks,
                        onClose = {
                            openEditorRequest = null
                            rootFocusManager.clearFocus(force = true)
                            val imm = context.getSystemService(InputMethodManager::class.java)
                            imm?.hideSoftInputFromWindow(rootView.windowToken, 0)
                            appStore.syncOnForeground()
                        }
                    )
                }
            }

            ComposeFanMenuOverlay(
                visible = showComposeMenu && !isModalBlocking,
                lang = lang,
                quietMode = quietMode,
                reduceMotion = reduceMotion,
                onDismiss = { showComposeMenu = false },
                onWriteJournal = {
                    showComposeMenu = false
                    activeTab = PeelDockTab.JOURNAL
                    openComposeDraft()
                },
                onMoodCheckIn = {
                    showComposeMenu = false
                    requestRootModal(RootModalRoute.QuickCheckIn(false))
                },
                modifier = Modifier.zIndex(30f)
            )

            if (!isModalBlocking) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .zIndex(35f)
                ) {
                    RootModalSheetsHost(
                        activeModal = activeRootModal,
                        appStore = appStore,
                        appState = appState,
                        billingWrapper = billingWrapper,
                        rewardedAdService = rewardedAdService,
                        isPrivacyOptionsRequired = isPrivacyOptionsRequired,
                        onOpenPrivacyOptions = {
                            val activity = context.findHostActivity() ?: return@RootModalSheetsHost
                            umpConsentManager?.showPrivacyOptionsForm(activity)
                        },
                        lastShownAd = lastShownAdProvider?.invoke(),
                        onRequestLinkGoogleAccount = if (googleSignInManager?.isConfigured == true) {
                            {
                                val activity = context.findHostActivity()
                                val manager = googleSignInManager
                                scope.launch {
                                    if (activity == null) {
                                        enqueueToast(
                                            L10n.text("android.account.linkFailed", lang),
                                            null,
                                            null,
                                            null
                                        )
                                        return@launch
                                    }
                                    when (val outcome = manager.signIn(activity)) {
                                        is GoogleSignInOutcome.Success -> {
                                            val linked = appStore.linkAccount(
                                                subjectId = outcome.subjectId,
                                                idToken = outcome.idToken,
                                                provider = "google",
                                                nonce = outcome.rawNonce
                                            )
                                            if (linked) {
                                                val restoreStatus = billingWrapper.restorePurchasesWithStatus()
                                                appStore.syncOnForeground()
                                                if (restoreStatus == BillingRestoreStatus.ACCOUNT_CONFLICT) {
                                                    enqueueToast(
                                                        L10n.text("android.paywall.accountConflict", lang),
                                                        null,
                                                        null,
                                                        null
                                                    )
                                                } else {
                                                    enqueueToast(
                                                        L10n.text("android.shelf.accountLinked", lang),
                                                        UIStickerAsset.BADGE_CLOUD_SYNCED.key,
                                                        null,
                                                        null
                                                    )
                                                }
                                            } else {
                                                enqueueToast(
                                                    L10n.text("android.account.linkFailed", lang),
                                                    null,
                                                    null,
                                                    null
                                                )
                                            }
                                        }
                                        GoogleSignInOutcome.Canceled -> Unit
                                        GoogleSignInOutcome.NotConfigured -> {
                                            enqueueToast(
                                                L10n.text("android.account.linkUnavailable", lang),
                                                null,
                                                null,
                                                null
                                            )
                                        }
                                        GoogleSignInOutcome.NoAccounts,
                                        GoogleSignInOutcome.Failed -> {
                                            enqueueToast(
                                                L10n.text("android.account.linkFailed", lang),
                                                null,
                                                null,
                                                null
                                            )
                                        }
                                    }
                                }
                            }
                        } else {
                            null
                        },
                        callbacks = callbacks,
                        onDismiss = ::dismissCurrentModalAndQueueNext
                    )
                }
            }

            if (appState.needsOnboarding) {
                OnboardingOverlay(
                    appStore = appStore,
                    onCompletedWriteFirstPage = { initialSticker ->
                        activeTab = PeelDockTab.JOURNAL
                        openComposeDraft(initialStickerKey = initialSticker)
                    },
                    onCompletedSkipToJournal = {
                        activeTab = PeelDockTab.JOURNAL
                    },
                    modifier = Modifier.zIndex(40f)
                )
            }

            if (appState.isLocked) {
                LockScreenOverlay(
                    appStore = appStore,
                    appState = appState,
                    modifier = Modifier.zIndex(50f)
                )
            }

            if (appState.isPrivacyShieldActive) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(colors.canvas.copy(alpha = 0.94f))
                        .zIndex(60f)
                ) {
                    PaperGrainOverlay(opacity = 0.05f, modifier = Modifier.matchParentSize())
                }
            }

            if (!appState.isLocked) {
                AppToastBanner(
                    toast = activeToast,
                    onDismiss = {
                        val next = queuedPassiveToast
                        queuedPassiveToast = null
                        activeToast = next
                    },
                    onTriggerAction = { triggered ->
                        val next = queuedPassiveToast
                        queuedPassiveToast = null
                        activeToast = next
                        triggered.onAction?.invoke()
                    },
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .statusBarsPadding()
                        .zIndex(75f)
                )
            }

            PeelFlightOverlay(
                controller = flightController,
                modifier = Modifier.zIndex(80f)
            )

            val ops = appState.clientOpsConfig
            val currentVersionCode = remember(context) {
                runCatching {
                    val info = context.packageManager.getPackageInfo(context.packageName, 0)
                    PackageInfoCompat.getLongVersionCode(info)
                }.getOrDefault(Long.MAX_VALUE)
            }
            val needsForceUpdate = ops.minSupportedAndroidVersionCode > 1 &&
                currentVersionCode < ops.minSupportedAndroidVersionCode.toLong()
            if (needsForceUpdate) {
                val uriHandler = LocalUriHandler.current
                AlertDialog(
                    onDismissRequest = {},
                    containerColor = colors.paperCream,
                    title = {
                        Text(
                            text = L10n.text("ops.forceUpdateTitle", lang),
                            style = PeelTypography.cardTitle,
                            color = colors.ink
                        )
                    },
                    text = {
                        Text(
                            text = L10n.text("ops.forceUpdateBody", lang),
                            style = PeelTypography.body(sizeSp = 14.5f),
                            color = colors.inkSecondary
                        )
                    },
                    confirmButton = {
                        TextButton(
                            onClick = {
                                runCatching {
                                    uriHandler.openUri(
                                        "https://play.google.com/store/apps/details?id=${BillingClientWrapper.PLAY_PACKAGE_ID}"
                                    )
                                }
                            }
                        ) {
                            Text(
                                text = L10n.text("ops.forceUpdateAction", lang),
                                color = colors.lavender,
                                fontWeight = FontWeight.Bold
                            )
                        }
                    }
                )
            } else if (ops.maintenanceMode && !appState.isLocked) {
                val message = ops.maintenanceMessage(lang).ifBlank { L10n.text("ops.maintenanceTitle", lang) }
                Box(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .statusBarsPadding()
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(colors.butterSoft)
                        .border(BorderStroke(1.dp, colors.stitchLine), RoundedCornerShape(14.dp))
                        .padding(horizontal = 14.dp, vertical = 10.dp)
                        .zIndex(70f)
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            text = L10n.text("ops.maintenanceTitle", lang),
                            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Bold),
                            color = colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = message,
                            style = PeelTypography.caption(),
                            color = colors.inkSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RootModalSheetsHost(
    activeModal: RootModalRoute?,
    appStore: PeelAppStore,
    appState: PeelAppState,
    billingWrapper: BillingClientWrapper,
    rewardedAdService: RewardedAdService,
    isPrivacyOptionsRequired: Boolean,
    onOpenPrivacyOptions: () -> Unit,
    lastShownAd: ShownAdMetadata?,
    onRequestLinkGoogleAccount: (() -> Unit)?,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    when (activeModal) {
        null -> Unit
        is RootModalRoute.QuickCheckIn -> QuickCheckInSheet(
            appStore = appStore,
            appState = appState,
            pureJarDropOnly = activeModal.pureJarDropOnly,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.Paywall -> PaywallSheet(
            appStore = appStore,
            appState = appState,
            billingWrapper = billingWrapper,
            callbacks = callbacks,
            onDismiss = onDismiss,
            initialWinback = activeModal.initialWinback,
            showWeeklyOption = appState.paywallConfig.showWeeklyOption,
            showLifetimeOption = appState.paywallConfig.showLifetimeOption
        )
        RootModalRoute.Ledger -> FishLedgerSheet(
            appState = appState,
            onDismiss = onDismiss
        )
        RootModalRoute.Settings -> SettingsSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            isPrivacyOptionsRequired = isPrivacyOptionsRequired,
            onOpenPrivacyOptions = onOpenPrivacyOptions,
            lastShownAd = lastShownAd,
            onRequestLinkGoogleAccount = onRequestLinkGoogleAccount,
            onDismiss = onDismiss
        )
        RootModalRoute.Quests -> QuestSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.ShopModal -> {
            val colors = Palette.current
            ModalBottomSheet(
                onDismissRequest = onDismiss,
                sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
                containerColor = colors.canvas
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .fillMaxHeight(0.94f)
                        .navigationBarsPadding()
                ) {
                    ShopScreen(
                        appStore = appStore,
                        appState = appState,
                        isRootTab = false,
                        initialTabName = activeModal.initialTab,
                        highlightItemId = null,
                        callbacks = callbacks,
                        billingWrapper = billingWrapper,
                        onCloseModal = onDismiss
                    )
                }
            }
        }
        is RootModalRoute.MoodJar -> StickerJarSheet(
            monthKey = activeModal.monthKey,
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.Report -> ReportSheet(
            initialMonthKey = activeModal.initialMonthKey,
            appState = appState,
            onDismiss = onDismiss
        )
        is RootModalRoute.Shortfall -> FishShortfallReplenishSheet(
            shortfall = activeModal.shortfall,
            appStore = appStore,
            appState = appState,
            rewardedAdService = rewardedAdService,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.ReadingMode -> ReadingModeDialog(
            folderId = activeModal.folderId,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.Export -> ExportSheet(
            singleEntryId = activeModal.singleEntryId,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.ShareCard -> ShareCardSheet(
            initialKind = activeModal.kind,
            entryId = activeModal.entryId,
            monthKey = activeModal.monthKey,
            appState = appState,
            onDismiss = onDismiss
        )
        is RootModalRoute.ReturnLetter -> PenguinReturnLetterSheet(
            daysAway = activeModal.daysAway,
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
        is RootModalRoute.LevelUpGift -> PenguinLevelUpGiftSheet(
            level = activeModal.level,
            appStore = appStore,
            appState = appState,
            rewardedAdService = rewardedAdService,
            callbacks = callbacks,
            onDismiss = onDismiss
        )
    }
}

@Composable
private fun PeelBottomDock(
    activeTab: PeelDockTab,
    showComposeMenu: Boolean,
    lang: String,
    quietMode: Boolean,
    reduceMotion: Boolean,
    flightController: PeelFlightController,
    onSelectTab: (PeelDockTab) -> Unit,
    onToggleComposeMenu: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val trayFill = if (colors.isDark) {
        Brush.verticalGradient(listOf(colors.elevated, colors.paperCream))
    } else {
        Brush.verticalGradient(
            listOf(
                colors.paperCream,
                colors.elevated,
                colors.woodWarm.copy(alpha = 0.26f)
            )
        )
    }

    Box(
        contentAlignment = Alignment.BottomCenter,
        modifier = modifier
            .navigationBarsPadding()
            .padding(top = 24.dp, start = 18.dp, end = 18.dp, bottom = 8.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(80.dp)
                .shadow(
                    elevation = 10.dp,
                    shape = CircleShape,
                    ambientColor = colors.shadow.copy(alpha = if (colors.isDark) 0.42f else 0.18f),
                    spotColor = colors.shadow.copy(alpha = if (colors.isDark) 0.45f else 0.20f)
                )
                .clip(CircleShape)
                .background(trayFill)
                .border(
                    width = 1.4.dp,
                    brush = Brush.verticalGradient(
                        listOf(
                            colors.stickerWhite.copy(alpha = if (colors.isDark) 0.10f else 0.68f),
                            colors.stickerWhite.copy(alpha = if (colors.isDark) 0.03f else 0.20f),
                            Color.Transparent
                        )
                    ),
                    shape = CircleShape
                )
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .height(80.dp)
                .padding(horizontal = 8.dp)
        ) {
            DockTabButton(
                tab = PeelDockTab.JOURNAL,
                activeTab = activeTab,
                asset = UIStickerAsset.NAV_JOURNAL,
                anchorId = FlightAnchorID.DOCK_JOURNAL,
                title = L10n.text("tab.journal", lang),
                unselectedTilt = -6f,
                quietMode = quietMode,
                reduceMotion = reduceMotion,
                flightController = flightController,
                onSelect = { onSelectTab(PeelDockTab.JOURNAL) },
                modifier = Modifier.weight(1f)
            )
            DockTabButton(
                tab = PeelDockTab.CALENDAR,
                activeTab = activeTab,
                asset = UIStickerAsset.NAV_CALENDAR,
                anchorId = FlightAnchorID.DOCK_CALENDAR,
                title = L10n.text("tab.calendar", lang),
                unselectedTilt = 4f,
                quietMode = quietMode,
                reduceMotion = reduceMotion,
                flightController = flightController,
                onSelect = { onSelectTab(PeelDockTab.CALENDAR) },
                modifier = Modifier.weight(1f)
            )

            DockCenterComposeButton(
                visible = !showComposeMenu,
                accessibilityLabel = L10n.text(
                    if (showComposeMenu) "dock.compose.menuClose" else "home.newEntry",
                    lang
                ),
                flightController = flightController,
                onClick = {
                    PeelHaptics.soft(context)
                    onToggleComposeMenu()
                }
            )

            DockTabButton(
                tab = PeelDockTab.PENGUIN,
                activeTab = activeTab,
                asset = UIStickerAsset.NAV_PENGUIN_ROOM,
                anchorId = FlightAnchorID.DOCK_PENGUIN,
                title = L10n.text("tab.penguin", lang),
                unselectedTilt = -3f,
                quietMode = quietMode,
                reduceMotion = reduceMotion,
                flightController = flightController,
                onSelect = { onSelectTab(PeelDockTab.PENGUIN) },
                modifier = Modifier.weight(1f)
            )
            DockTabButton(
                tab = PeelDockTab.SHELF,
                activeTab = activeTab,
                asset = UIStickerAsset.SHOP_STOREFRONT,
                anchorId = FlightAnchorID.DOCK_SHELF,
                title = L10n.text("tab.shelf", lang),
                unselectedTilt = 5f,
                quietMode = quietMode,
                reduceMotion = reduceMotion,
                flightController = flightController,
                onSelect = { onSelectTab(PeelDockTab.SHELF) },
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun DockCenterComposeButton(
    visible: Boolean,
    accessibilityLabel: String,
    flightController: PeelFlightController?,
    scaleMultiplier: Float = 1f,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val quiet = LocalQuietMode.current
    var pressed by remember { mutableStateOf(false) }
    val pressScale by animateFloatAsState(
        targetValue = if (pressed) 0.93f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "composePlusScale"
    )
    val plusBitmap = remember(context) {
        AssetBitmapCache.load(context, UIStickerAsset.NAV_COMPOSE_PLUS.key)
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = 84.dp, height = 80.dp)
            .zIndex(2f)
            .then(
                if (flightController != null) {
                    Modifier.flightAnchor(FlightAnchorID.DOCK_COMPOSE, flightController)
                } else {
                    Modifier
                }
            )
            .semantics {
                role = Role.Button
                contentDescription = accessibilityLabel
            }
            .pointerInput(onClick) {
                detectTapGestures(
                    onPress = {
                        pressed = true
                        tryAwaitRelease()
                        pressed = false
                    },
                    onTap = { onClick() }
                )
            }
    ) {
        val itemModifier = Modifier
            .offset(y = (-22).dp)
            .graphicsLayer {
                scaleX = pressScale * scaleMultiplier
                scaleY = pressScale * scaleMultiplier
                alpha = if (visible) 1f else 0f
            }

        if (plusBitmap != null) {
            Image(
                bitmap = plusBitmap,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = itemModifier.size(width = 76.dp, height = 104.dp)
            )
        } else {
            StickerImageView(
                asset = UIStickerAsset.NAV_COMPOSE_PLUS,
                size = 76.dp,
                modifier = itemModifier
            )
        }
    }
}

@Composable
private fun DockTabButton(
    tab: PeelDockTab,
    activeTab: PeelDockTab,
    asset: UIStickerAsset,
    anchorId: String,
    title: String,
    unselectedTilt: Float,
    quietMode: Boolean,
    reduceMotion: Boolean,
    flightController: PeelFlightController,
    onSelect: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val isSelected = tab == activeTab
    val bounceStamp = flightController.bouncingAnchors[anchorId]
    var isBouncing by remember { mutableStateOf(false) }

    LaunchedEffect(bounceStamp) {
        if (bounceStamp != null) {
            isBouncing = true
            delay(360L)
            isBouncing = false
        }
    }

    val isHighlighted = isSelected || isBouncing
    val targetScale = when {
        isBouncing -> 1.14f
        isSelected -> 1.00f
        else -> 0.90f
    }
    val scale by animateFloatAsState(
        targetValue = targetScale,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, reduceMotion, quietMode),
        label = "dockTabScale"
    )
    val tilt by animateFloatAsState(
        targetValue = if (isSelected) 0f else unselectedTilt,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, reduceMotion, quietMode),
        label = "dockTabTilt"
    )
    val offsetY by animateFloatAsState(
        targetValue = if (isSelected) -2f else 0f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, reduceMotion, quietMode),
        label = "dockTabOffsetY"
    )
    val indicatorColor = if (colors.isDark) colors.sage else Color(0xFF58775A)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .height(80.dp)
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .flightAnchor(anchorId, flightController)
            .semantics {
                role = Role.Tab
                contentDescription = title
                selected = isSelected
            }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) {
                PeelHaptics.selection(context)
                onSelect()
            }
    ) {
        if (isSelected) {
            DockSelectedPad(modifier = Modifier.offset(y = (-2).dp))
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(1.5.dp),
            modifier = Modifier.offset(y = offsetY.dp)
        ) {
            StickerImageView(
                asset = asset,
                size = 40.dp,
                saturation = if (isHighlighted) 1f else 0.78f,
                modifier = Modifier.graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                    rotationZ = tilt
                    alpha = if (isHighlighted) 1f else 0.80f
                }
            )
            Text(
                text = title,
                style = PeelTypography.body(
                    sizeSp = 10.5f,
                    weight = if (isSelected) FontWeight.Bold else FontWeight.SemiBold
                ),
                color = if (isSelected) colors.ink else colors.inkSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        if (isSelected) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 3.dp)
                    .size(width = 18.dp, height = 3.5.dp)
                    .clip(CircleShape)
                    .background(indicatorColor)
            )
        }
    }
}

@Composable
private fun DockSelectedPad(modifier: Modifier = Modifier) {
    val colors = Palette.current
    val shape = RoundedCornerShape(18.dp)
    val fill = if (colors.isDark) {
        colors.waxSage.copy(alpha = 0.34f)
    } else {
        colors.sageSoft
    }
    val borderColor = if (colors.isDark) {
        colors.sage.copy(alpha = 0.75f)
    } else {
        colors.waxSage.copy(alpha = 0.88f)
    }

    Box(
        modifier = modifier
            .size(width = 62.dp, height = 64.dp)
            .shadow(
                elevation = if (colors.isDark) 4.dp else 3.dp,
                shape = shape,
                ambientColor = colors.shadow.copy(alpha = if (colors.isDark) 0.34f else 0.12f),
                spotColor = colors.shadow.copy(alpha = if (colors.isDark) 0.34f else 0.12f)
            )
            .clip(shape)
            .background(fill)
            .drawBehind {
                if (!colors.isDark) {
                    drawRect(color = colors.waxSage.copy(alpha = 0.14f))
                }
                val strokeW = 1.4.dp.toPx()
                val half = strokeW * 0.5f
                drawRoundRect(
                    color = borderColor,
                    topLeft = Offset(half, half),
                    size = Size(max(1f, size.width - strokeW), max(1f, size.height - strokeW)),
                    cornerRadius = CornerRadius(18.dp.toPx(), 18.dp.toPx()),
                    style = Stroke(
                        width = strokeW,
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
    )
}

@Composable
private fun ComposeFanMenuOverlay(
    visible: Boolean,
    lang: String,
    quietMode: Boolean,
    reduceMotion: Boolean,
    onDismiss: () -> Unit,
    onWriteJournal: () -> Unit,
    onMoodCheckIn: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val density = LocalDensity.current
    val isLargeFontScale = density.fontScale >= 1.35f
    val flatMotion = reduceMotion || quietMode

    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(),
        exit = fadeOut(),
        modifier = modifier.fillMaxSize()
    ) {
        Box(
            contentAlignment = Alignment.BottomCenter,
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(colors.ink.copy(alpha = if (colors.isDark) 0.50f else 0.24f))
                    .semantics {
                        role = Role.Button
                        contentDescription = L10n.text("dock.compose.menuClose", lang)
                    }
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null
                    ) {
                        PeelHaptics.soft(context, 0.45f)
                        onDismiss()
                    }
            )

            Box(
                contentAlignment = Alignment.BottomCenter,
                modifier = Modifier
                    .navigationBarsPadding()
                    .padding(bottom = 134.dp)
                    .AnimatedFanEntrance(flatMotion = flatMotion)
            ) {
                if (isLargeFontScale) {
                    Column(
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.padding(horizontal = 28.dp)
                    ) {
                        ComposeFloatingCard(
                            title = L10n.text("dock.compose.writeJournal", lang),
                            asset = UIStickerAsset.NAV_JOURNAL,
                            tint = colors.lavenderSoft,
                            stitchColor = colors.lavender,
                            tiltDegrees = 0f,
                            horizontal = true,
                            onClick = {
                                PeelHaptics.soft(context)
                                onWriteJournal()
                            }
                        )
                        ComposeFloatingCard(
                            title = L10n.text("dock.compose.moodCheckIn", lang),
                            asset = UIStickerAsset.VIEW_MOOD,
                            tint = colors.butterSoft,
                            stitchColor = colors.waxSage,
                            tiltDegrees = 0f,
                            horizontal = true,
                            onClick = {
                                PeelHaptics.soft(context)
                                onMoodCheckIn()
                            }
                        )
                    }
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        ComposeFloatingCard(
                            title = L10n.text("dock.compose.writeJournal", lang),
                            asset = UIStickerAsset.NAV_JOURNAL,
                            tint = colors.lavenderSoft,
                            stitchColor = colors.lavender,
                            tiltDegrees = if (flatMotion) 0f else -2.6f,
                            horizontal = false,
                            onClick = {
                                PeelHaptics.soft(context)
                                onWriteJournal()
                            }
                        )
                        ComposeFloatingCard(
                            title = L10n.text("dock.compose.moodCheckIn", lang),
                            asset = UIStickerAsset.VIEW_MOOD,
                            tint = colors.butterSoft,
                            stitchColor = colors.waxSage,
                            tiltDegrees = if (flatMotion) 0f else 2.6f,
                            horizontal = false,
                            onClick = {
                                PeelHaptics.soft(context)
                                onMoodCheckIn()
                            }
                        )
                    }
                }
            }

            DockCenterComposeButton(
                visible = true,
                accessibilityLabel = L10n.text("dock.compose.menuClose", lang),
                flightController = null,
                scaleMultiplier = if (flatMotion) 1f else 1.05f,
                onClick = {
                    PeelHaptics.soft(context, 0.5f)
                    onDismiss()
                },
                modifier = Modifier
                    .navigationBarsPadding()
                    .padding(bottom = 8.dp)
            )
        }
    }
}

@Composable
private fun Modifier.AnimatedFanEntrance(flatMotion: Boolean): Modifier {
    if (flatMotion) return this
    var mounted by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { mounted = true }
    val scale by animateFloatAsState(
        targetValue = if (mounted) 1f else 0.72f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY),
        label = "fanCardScale"
    )
    val dy by animateFloatAsState(
        targetValue = if (mounted) 0f else 26f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY),
        label = "fanCardOffset"
    )
    return this.graphicsLayer {
        transformOrigin = TransformOrigin(0.5f, 1f)
        scaleX = scale
        scaleY = scale
        translationY = dy.dp.toPx()
    }
}

@Composable
private fun ComposeFloatingCard(
    title: String,
    asset: UIStickerAsset,
    tint: Color,
    stitchColor: Color,
    tiltDegrees: Float,
    horizontal: Boolean,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(22.dp)
    val baseFill = if (colors.isDark) colors.elevated else colors.paperCream
    val tintAlpha = if (colors.isDark) 0.16f else 0.42f
    val stitchAlpha = if (colors.isDark) 0.65f else 0.55f

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .then(
                if (horizontal) {
                    Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 62.dp)
                } else {
                    Modifier.size(width = 130.dp, height = 104.dp)
                }
            )
            .graphicsLayer { rotationZ = tiltDegrees }
            .shadow(
                elevation = 10.dp,
                shape = shape,
                ambientColor = colors.shadow.copy(alpha = if (colors.isDark) 0.48f else 0.24f),
                spotColor = colors.shadow.copy(alpha = if (colors.isDark) 0.48f else 0.24f)
            )
            .clip(shape)
            .background(baseFill)
            .drawWithContent {
                drawRect(color = tint.copy(alpha = tintAlpha))
                drawContent()
                val inset = 4.dp.toPx()
                val innerW = max(1f, size.width - inset * 2f)
                val innerH = max(1f, size.height - inset * 2f)
                val innerR = 18.dp.toPx()
                drawRoundRect(
                    color = stitchColor.copy(alpha = stitchAlpha),
                    topLeft = Offset(inset, inset),
                    size = Size(innerW, innerH),
                    cornerRadius = CornerRadius(innerR, innerR),
                    style = Stroke(
                        width = 1.2.dp.toPx(),
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.65f)), shape)
            .semantics {
                role = Role.Button
                contentDescription = title
            }
            .clickable(onClick = onClick)
            .padding(
                horizontal = if (horizontal) 18.dp else 14.dp,
                vertical = if (horizontal) 12.dp else 14.dp
            )
    ) {
        if (horizontal) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StickerImageView(asset = asset, size = 40.dp)
                Text(
                    text = title,
                    style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(modifier = Modifier.weight(1f))
            }
        } else {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                StickerImageView(
                    asset = asset,
                    size = 48.dp,
                    modifier = Modifier.graphicsLayer { rotationZ = tiltDegrees * 1.1f }
                )
                Text(
                    text = title,
                    style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

private fun Context.findHostActivity(): Activity? {
    var current: Context? = this
    while (current is ContextWrapper) {
        if (current is Activity) return current
        current = current.baseContext
    }
    return null
}
