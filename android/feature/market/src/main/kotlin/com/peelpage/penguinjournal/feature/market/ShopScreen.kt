package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryBadge
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryKind
import com.peelpage.penguinjournal.core.designsystem.component.EmptyStage
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerGearBadgeIcon
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBar
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBarStyle
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentItem
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigPropOverride
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.pricing.ProExpiryAlertKind
import com.peelpage.penguinjournal.core.domain.pricing.ProMembershipStatus
import com.peelpage.penguinjournal.core.domain.pricing.ProPerks
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.collectAsState
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsParamKey
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.billing.BillingClientWrapper
import com.peelpage.penguinjournal.core.platform.billing.BillingPurchaseOutcome
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

enum class ShopTab(val rawValue: String, val itemKinds: Set<ShopItemKind>) {
    STICKERS("stickers", emptySet()),
    FOOD("food", setOf(ShopItemKind.FOOD)),
    OUTFITS("outfits", setOf(ShopItemKind.OUTFIT)),
    DECOR("decor", setOf(ShopItemKind.DECOR)),
    ITEMS("items", setOf(ShopItemKind.CONSUMABLE, ShopItemKind.BUNDLE)),
    GACHA("gacha", emptySet());

    val titleKey: String
        get() = "shopv2.tab.$rawValue"

    companion object {
        fun fromRaw(raw: String?): ShopTab? {
            if (raw.isNullOrBlank()) return null
            val normalized = raw.trim().lowercase()
            if (normalized == "treats") return FOOD
            return entries.firstOrNull {
                it.rawValue.equals(normalized, ignoreCase = true) ||
                    it.name.equals(normalized, ignoreCase = true)
            }
        }
    }
}

@Composable
fun ShopScreen(
    appStore: PeelAppStore,
    appState: PeelAppState,
    isRootTab: Boolean,
    initialTabName: String?,
    highlightItemId: String?,
    callbacks: PeelRootCallbacks,
    billingWrapper: BillingClientWrapper? = null,
    onCloseModal: (() -> Unit)? = null,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()

    var selectedTab by rememberSaveable {
        mutableStateOf(ShopTab.fromRaw(initialTabName) ?: ShopTab.STICKERS)
    }
    var selectedPack by remember { mutableStateOf<StickerPack?>(null) }
    var selectedItem by remember { mutableStateOf<ShopItem?>(null) }
    var unboxingPack by remember { mutableStateOf<StickerPack?>(null) }
    var lastHandledHighlight by rememberSaveable { mutableStateOf<String?>(null) }

    LaunchedEffect(initialTabName) {
        val matched = ShopTab.fromRaw(initialTabName)
        if (matched != null) {
            selectedTab = matched
        }
    }

    LaunchedEffect(highlightItemId, appState.catalogPacks.size, appState.shopItems.size) {
        val targetId = highlightItemId?.trim().orEmpty()
        if (targetId.isNotEmpty() && targetId != lastHandledHighlight) {
            val matchedPack = appState.catalogPacks.firstOrNull {
                it.id == targetId || it.slug == targetId
            }
            val matchedItem = appState.shopItems.firstOrNull { it.id == targetId }
            if (matchedPack != null) {
                lastHandledHighlight = targetId
                selectedTab = ShopTab.STICKERS
                selectedPack = matchedPack
            } else if (matchedItem != null) {
                lastHandledHighlight = targetId
                val tabForKind = ShopTab.entries.firstOrNull { matchedItem.kind in it.itemKinds }
                if (tabForKind != null) selectedTab = tabForKind
                selectedItem = matchedItem
            }
        }
    }

    val currentMonthKey = remember {
        DateKeys.month(DateKeys.day(System.currentTimeMillis()))
    }
    val canClaimProMonthlyGift = ProPerks.canClaimMonthlyGift(
        isPro = appState.isPro,
        monthKey = currentMonthKey,
        claimedMonths = appState.claimedProPerkMonths
    )
    val hasUnclaimedQuests = remember(
        appState.dailyQuests,
        appState.achievements,
        appState.claimedDailyQuestIdsToday,
        appState.claimedAchievementIds,
        appState.entries.size,
        appState.jarRecords.size,
        appState.caredPenguinToday,
        appState.ownedPackIds.size,
        appState.ownedItemQuantities.size
    ) {
        appStore.hasAnyUnclaimedQuestOrAchievement()
    }

    val segmentItems = remember(lang, canClaimProMonthlyGift) {
        ShopTab.entries.map { entry ->
            WashiSegmentItem(
                value = entry,
                title = L10n.text(entry.titleKey, lang),
                badgeDot = entry == ShopTab.ITEMS && canClaimProMonthlyGift
            )
        }
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas)
    ) {
        PaperGrainOverlay(opacity = 0.055f, seed = 0x53484F50L, modifier = Modifier.matchParentSize())

        Column(
            modifier = Modifier
                .fillMaxSize()
                .then(if (isRootTab) Modifier.statusBarsPadding() else Modifier)
                .verticalScroll(rememberScrollState())
        ) {
            ShopTopActionBar(
                appState = appState,
                isRootTab = isRootTab,
                showInlineTitle = selectedTab == ShopTab.GACHA,
                canClaimProMonthlyGift = canClaimProMonthlyGift,
                hasUnclaimedQuests = hasUnclaimedQuests,
                onProClick = {
                    if (appState.isPro && canClaimProMonthlyGift) {
                        selectedTab = ShopTab.ITEMS
                    } else {
                        callbacks.onOpenPaywall()
                    }
                },
                onQuestsClick = callbacks.onOpenQuests,
                onFishClick = callbacks.onOpenLedger,
                onSettingsClick = callbacks.onOpenSettings,
                onCloseModal = { onCloseModal?.invoke() }
            )

            if (selectedTab != ShopTab.GACHA) {
                ShopWoodenStallBanner(appState = appState)
                val membership = appState.proMembership
                if (membership.alertKind != ProExpiryAlertKind.NONE) {
                    ShopProExpiryReminderStrip(
                        membership = membership,
                        languageCode = lang,
                        onOpenPaywall = callbacks.onOpenPaywall
                    )
                }
            }

            WashiSegmentBar(
                selection = selectedTab,
                items = segmentItems,
                onSelect = { selectedTab = it },
                style = WashiSegmentBarStyle.WOOD_TAG,
                modifier = Modifier.padding(horizontal = 12.dp)
            )

            Spacer(modifier = Modifier.height(if (selectedTab == ShopTab.GACHA) 8.dp else 10.dp))

            ShopShelfBody(
                selectedTab = selectedTab,
                appStore = appStore,
                appState = appState,
                callbacks = callbacks,
                billingWrapper = billingWrapper,
                onSelectPack = { selectedPack = it },
                onSelectItem = { selectedItem = it }
            )

            Spacer(modifier = Modifier.height(if (isRootTab) 28.dp else 36.dp))
        }
    }

    val activePack = selectedPack
    if (activePack != null) {
        PackDetailSheet(
            pack = activePack,
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = { selectedPack = null },
            onTrySticker = { firstKey ->
                selectedPack = null
                onCloseModal?.invoke()
                callbacks.onOpenTodayCompose(null, firstKey)
            },
            onPurchased = { purchasedPack ->
                selectedPack = null
                scope.launch {
                    delay(260L)
                    unboxingPack = purchasedPack
                }
            }
        )
    }

    val packToUnbox = unboxingPack
    if (packToUnbox != null) {
        StickerPackUnboxingDialog(
            pack = packToUnbox,
            languageCode = lang,
            quietMode = appState.penguinState.quietMode,
            onDismiss = { unboxingPack = null }
        )
    }

    val activeItem = selectedItem
    if (activeItem != null) {
        ShopItemDetailSheet(
            item = activeItem,
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = { selectedItem = null },
            onJumpToGacha = { selectedTab = ShopTab.GACHA }
        )
    }
}

@Composable
private fun ShopProExpiryReminderStrip(
    membership: ProMembershipStatus,
    languageCode: String,
    onOpenPaywall: () -> Unit
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(14.dp)
    val message = if (membership.alertKind == ProExpiryAlertKind.EXPIRING_SOON && membership.daysRemaining != null) {
        L10n.format("android.paywall.expiringSoon", languageCode, membership.daysRemaining.toString())
    } else {
        L10n.text("android.paywall.expiredBanner", languageCode)
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp, bottom = 10.dp)
            .clip(shape)
            .background(colors.coral.copy(alpha = 0.14f))
            .border(BorderStroke(1.dp, colors.coral.copy(alpha = 0.5f)), shape)
            .clickable(onClick = onOpenPaywall)
            .padding(horizontal = 12.dp, vertical = 9.dp)
    ) {
        StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 20.dp)
        Text(
            text = message,
            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
            color = colors.ink,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Text(
            text = L10n.text("android.paywall.renewNow", languageCode),
            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
            color = colors.coral,
            maxLines = 1
        )
    }
}

@Composable
private fun ShopTopActionBar(
    appState: PeelAppState,
    isRootTab: Boolean,
    showInlineTitle: Boolean,
    canClaimProMonthlyGift: Boolean,
    hasUnclaimedQuests: Boolean,
    onProClick: () -> Unit,
    onQuestsClick: () -> Unit,
    onFishClick: () -> Unit,
    onSettingsClick: () -> Unit,
    onCloseModal: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier.fillMaxWidth()
        ) {
            if (isRootTab) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    ShopProHeaderButton(
                        isPro = appState.isPro,
                        showCoralDot = canClaimProMonthlyGift,
                        a11yLabel = L10n.text("shelf.pro", lang),
                        onClick = {
                            PeelHaptics.soft(context)
                            onProClick()
                        }
                    )
                    ShopQuestsHeaderButton(
                        showCoralDot = hasUnclaimedQuests,
                        a11yLabel = L10n.text("progress.quests.title", lang),
                        onClick = {
                            PeelHaptics.soft(context)
                            onQuestsClick()
                        }
                    )
                }
            } else {
                MarketClosePillButton(
                    label = L10n.text("common.close", lang),
                    onClick = {
                        PeelHaptics.soft(context)
                        onCloseModal()
                    }
                )
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                if (!isRootTab) {
                    ShopQuestsHeaderButton(
                        showCoralDot = hasUnclaimedQuests,
                        a11yLabel = L10n.text("progress.quests.title", lang),
                        onClick = {
                            PeelHaptics.soft(context)
                            onQuestsClick()
                        }
                    )
                    if (appState.isPro) {
                        StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 22.dp)
                    }
                }

                FishChip(
                    amount = appState.fishBalance,
                    onClick = onFishClick
                )

                if (isRootTab) {
                    ShopSettingsHeaderButton(
                        a11yLabel = L10n.text("settings.title", lang),
                        onClick = {
                            PeelHaptics.soft(context)
                            onSettingsClick()
                        }
                    )
                }
            }
        }

        if (showInlineTitle) {
            Text(
                text = L10n.text("shopv2.stallTitle", lang),
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = 116.dp)
            )
        }
    }
}

@Composable
private fun ShopProHeaderButton(
    isPro: Boolean,
    showCoralDot: Boolean,
    a11yLabel: String,
    onClick: () -> Unit
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .semantics { contentDescription = a11yLabel }
            .clickable(onClick = onClick)
    ) {
        if (isPro) {
            Box {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(36.dp)
                        .shadow(3.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                        .clip(CircleShape)
                        .background(colors.paperCream.copy(alpha = 0.95f))
                        .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)), CircleShape)
                ) {
                    StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 22.dp)
                }

                if (showCoralDot) {
                    CoralNotificationDot(
                        sizeDp = 9,
                        modifier = Modifier
                            .align(Alignment.TopEnd)
                            .offset(x = 1.dp, y = (-1).dp)
                    )
                }
            }
        } else {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .height(36.dp)
                    .shadow(3.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                    .clip(CircleShape)
                    .background(colors.paperCream.copy(alpha = 0.96f))
                    .background(colors.lavenderSoft.copy(alpha = 0.42f))
                    .border(BorderStroke(1.dp, colors.lavender.copy(alpha = 0.65f)), CircleShape)
                    .padding(start = 8.dp, end = 10.dp)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 18.dp)
                Text(
                    text = "Pro",
                    style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun ShopQuestsHeaderButton(
    showCoralDot: Boolean,
    a11yLabel: String,
    onClick: () -> Unit
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .semantics { contentDescription = a11yLabel }
            .clickable(onClick = onClick)
    ) {
        Box {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(36.dp)
                    .shadow(3.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                    .clip(CircleShape)
                    .background(colors.paperCream.copy(alpha = 0.95f))
                    .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)), CircleShape)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_STREAK, size = 22.dp)
            }

            if (showCoralDot) {
                CoralNotificationDot(
                    sizeDp = 10,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .offset(x = 1.dp, y = (-1).dp)
                )
            }
        }
    }
}

@Composable
private fun ShopSettingsHeaderButton(
    a11yLabel: String,
    onClick: () -> Unit
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .semantics { contentDescription = a11yLabel }
            .clickable(onClick = onClick)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(36.dp)
                .shadow(3.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(CircleShape)
                .background(colors.paperCream.copy(alpha = 0.95f))
                .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)), CircleShape)
        ) {
            StickerGearBadgeIcon(side = 22.dp, tiltDegrees = -8f)
        }
    }
}

@Composable
private fun CoralNotificationDot(
    sizeDp: Int,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Box(
        modifier = modifier
            .size(sizeDp.dp)
            .clip(CircleShape)
            .background(colors.coral)
            .border(BorderStroke(1.5.dp, colors.paperCream), CircleShape)
    )
}

@Composable
private fun ShopWoodenStallBanner(appState: PeelAppState) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val stallBitmap = remember(context) { AssetBitmapCache.load(context, "scene_shop_stall") }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 4.dp)
    ) {
        Text(
            text = L10n.text("shopv2.stallTitle", lang),
            style = PeelTypography.displayTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 2.dp)
        )

        Box(
            contentAlignment = Alignment.TopCenter,
            modifier = Modifier
                .fillMaxWidth()
                .height(148.dp)
                .padding(horizontal = 10.dp)
        ) {
            if (stallBitmap != null) {
                Image(
                    bitmap = stallBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(RoundedCornerShape(20.dp))
                        .background(colors.woodWarm.copy(alpha = 0.45f))
                )
            }

            Box(
                contentAlignment = Alignment.TopCenter,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(122.dp)
                    .clipToBounds()
            ) {
                InteractivePenguinView(
                    penguinState = appState.penguinState,
                    baseState = PenguinAnimState.SHOPKEEPER,
                    propOverride = PenguinRigPropOverride.shopkeeper,
                    size = 94.dp,
                    allowDrag = false,
                    allowWander = false,
                    showGroundShadow = false,
                    modifier = Modifier.offset(y = 51.dp)
                )
            }
        }
    }
}

@Composable
private fun ShopShelfBody(
    selectedTab: ShopTab,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    billingWrapper: BillingClientWrapper?,
    onSelectPack: (StickerPack) -> Unit,
    onSelectItem: (ShopItem) -> Unit
) {
    val lang = appState.languageCode

    when (selectedTab) {
        ShopTab.STICKERS -> {
            val orderedPacks = remember(appState.catalogPacks, appState.ownedPackIds) {
                appState.catalogPacks
                    .filter { it.isAvailable }
                    .sortedWith(
                        compareBy<StickerPack> { appState.ownedPackIds.contains(it.id) }
                            .thenBy { it.sortOrder }
                    )
            }

            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                if (!appState.starterPackClaimed && billingWrapper != null) {
                    ShopStarterBoxBanner(
                        appState = appState,
                        billingWrapper = billingWrapper,
                        callbacks = callbacks,
                        modifier = Modifier.padding(horizontal = 16.dp)
                    )
                }

                if (orderedPacks.isEmpty()) {
                    EmptyStage(
                        stickerKey = UIStickerAsset.EMPTY_SHOP.key,
                        title = L10n.text("shop.empty.title", lang),
                        body = L10n.text("shop.empty.body", lang)
                    )
                } else {
                    WoodenCubbyShelf(
                        items = orderedPacks,
                        modifier = Modifier.padding(horizontal = 14.dp)
                    ) { pack ->
                        ShopStickerPackCard(
                            pack = pack,
                            owned = appState.ownedPackIds.contains(pack.id),
                            languageCode = lang,
                            onClick = { onSelectPack(pack) }
                        )
                    }
                }
            }
        }

        ShopTab.GACHA -> {
            GachaMachineSection(
                appStore = appStore,
                appState = appState,
                callbacks = callbacks
            )
        }

        ShopTab.FOOD, ShopTab.OUTFITS, ShopTab.DECOR, ShopTab.ITEMS -> {
            ShopGeneralItemsShelfContent(
                selectedTab = selectedTab,
                appStore = appStore,
                appState = appState,
                callbacks = callbacks,
                onSelectItem = onSelectItem
            )
        }
    }
}

@Composable
private fun ShopGeneralItemsShelfContent(
    selectedTab: ShopTab,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onSelectItem: (ShopItem) -> Unit
) {
    val lang = appState.languageCode
    val tabItems = remember(appState.shopItems, selectedTab) {
        appState.shopItems
            .filter {
                it.isAvailable &&
                    !it.id.startsWith("gacha_") &&
                    it.kind in selectedTab.itemKinds
            }
            .sortedBy { it.sortOrder }
    }

    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (selectedTab == ShopTab.ITEMS && appState.isPro) {
            ProMonthlyPerksCard(
                appStore = appStore,
                appState = appState,
                callbacks = callbacks,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
        }

        if (tabItems.isEmpty()) {
            EmptyStage(
                stickerKey = UIStickerAsset.EMPTY_SHOP.key,
                title = L10n.text("shop.empty.title", lang),
                body = L10n.text("shop.empty.body", lang)
            )
        } else {
            WoodenCubbyShelf(
                items = tabItems,
                modifier = Modifier.padding(horizontal = 14.dp)
            ) { item ->
                ShopItemCard(
                    item = item,
                    appStore = appStore,
                    appState = appState,
                    onClick = { onSelectItem(item) }
                )
            }
        }
    }
}

@Composable
private fun ShopStarterBoxBanner(
    appState: PeelAppState,
    billingWrapper: BillingClientWrapper,
    callbacks: PeelRootCallbacks,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    val priceText by billingWrapper.starterPackPrice.collectAsState()
    var isPurchasing by remember { mutableStateOf(false) }
    var showGachaOdds by remember { mutableStateOf(false) }

    LaunchedEffect(billingWrapper) {
        billingWrapper.refreshStarterPackProduct()
    }

    DeckledPaperCard(
        containerColor = colors.butterSoft,
        seed = 67,
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 12.dp),
        modifier = modifier
            .fillMaxWidth()
            .semantics {
                contentDescription = "${L10n.text("shopv2.starterBox.title", lang)}, ${L10n.text("shopv2.starterBox.contents", lang)}"
            }
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = L10n.text("shopv2.starterBox.title", lang),
                        style = PeelTypography.handwritten(18f),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(24.dp)
                            .clip(CircleShape)
                            .clickable {
                                PeelHaptics.soft(context)
                                showGachaOdds = true
                            }
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Info,
                            contentDescription = L10n.text("gacha.odds.title", lang),
                            tint = colors.inkSecondary,
                            modifier = Modifier.size(15.dp)
                        )
                    }
                }

                StitchedPillButton(
                    text = priceText,
                    onClick = {
                        if (isPurchasing) return@StitchedPillButton
                        isPurchasing = true
                        PeelHaptics.soft(context)
                        scope.launch {
                            val outcome = billingWrapper.purchaseStarterPack(context.findShopActivity())
                            isPurchasing = false
                            when (outcome) {
                                BillingPurchaseOutcome.PURCHASED,
                                BillingPurchaseOutcome.ALREADY_OWNED -> {
                                    AnalyticsService(context).track(
                                        eventName = AnalyticsEventName.STARTER_PACK_PURCHASE_SUCCESS,
                                        props = mapOf(AnalyticsParamKey.OFFER_ID to BillingClientWrapper.STARTER_PACK_PRODUCT_ID),
                                        optedOut = appState.analyticsOptOut
                                    )
                                    PeelHaptics.celebrate(context)
                                    SoundPlayer.play(EditorSFX.CHIME)
                                    callbacks.onShowToast(
                                        L10n.text("shopv2.starterBox.claimed", lang),
                                        "stk_outfit_head_beret",
                                        null,
                                        null
                                    )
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
                                else -> {
                                    callbacks.onShowToast(
                                        L10n.text("android.paywall.unavailable", lang),
                                        null,
                                        null,
                                        null
                                    )
                                }
                            }
                        }
                    },
                    role = StitchedPillRole.PRIMARY,
                    compact = true,
                    enabled = !isPurchasing
                )
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(7.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StarterBoxItemPill(
                    assetKey = "stk_outfit_head_beret",
                    kind = AssetCategoryKind.OUTFIT,
                    caption = L10n.text("shopv2.starterBox.itemBeret", lang),
                    languageCode = lang,
                    modifier = Modifier.weight(1f)
                )
                StarterBoxItemPill(
                    assetKey = UIStickerAsset.BADGE_FISH_COIN.key,
                    kind = AssetCategoryKind.FISH,
                    caption = "+150",
                    numeric = true,
                    languageCode = lang,
                    modifier = Modifier.weight(1f)
                )
                StarterBoxItemPill(
                    assetKey = "stk_item_gacha_voucher",
                    kind = AssetCategoryKind.CONSUMABLE,
                    caption = L10n.text("shopv2.starterBox.itemToken", lang),
                    languageCode = lang,
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }

    if (showGachaOdds) {
        GachaOddsModalSheet(
            languageCode = lang,
            onDismiss = { showGachaOdds = false }
        )
    }
}

private fun Context.findShopActivity(): Activity? {
    var cur: Context? = this
    while (cur is ContextWrapper) {
        if (cur is Activity) return cur
        cur = cur.baseContext
    }
    return null
}

@Composable
private fun StarterBoxItemPill(
    assetKey: String,
    kind: AssetCategoryKind,
    caption: String,
    languageCode: String,
    modifier: Modifier = Modifier,
    numeric: Boolean = false
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(12.dp)
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = modifier
            .clip(shape)
            .background(colors.paperCream.copy(alpha = 0.92f))
            .border(0.9.dp, colors.stitchLine.copy(alpha = 0.65f), shape)
            .padding(horizontal = 6.dp, vertical = 7.dp)
    ) {
        AssetCategoryBadge(kind = kind, compact = true, languageCode = languageCode)
        StickerArtwork(assetKey = assetKey, size = 34.dp)
        Text(
            text = caption,
            style = if (numeric) {
                PeelTypography.fishDigits.copy(fontWeight = FontWeight.Bold)
            } else {
                PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.SemiBold)
            },
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}
