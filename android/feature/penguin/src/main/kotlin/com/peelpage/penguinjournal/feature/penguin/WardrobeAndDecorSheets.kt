package com.peelpage.penguinjournal.feature.penguin

import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryBadge
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryKind
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseBlock
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseQuote
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitMetadata
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitSlot
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import com.peelpage.penguinjournal.core.domain.world.RoomBundleMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomDecorMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomLayoutHelper
import com.peelpage.penguinjournal.core.domain.world.RoomSlot
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
internal fun PenguinWardrobeSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()

    var selectedSlot by remember { mutableStateOf(PenguinOutfitSlot.HEAD) }
    var previewOutfit by remember { mutableStateOf(appState.penguinState.outfit) }
    var previewAnimState by remember { mutableStateOf(PenguinAnimState.IDLE) }
    var reactionJob by remember { mutableStateOf<Job?>(null) }
    var isBuying by remember { mutableStateOf(false) }

    val isPreviewingChanges = previewOutfit != appState.penguinState.outfit
    val slotTabs = remember(lang) {
        PenguinOutfitSlot.entries.map { slot -> slot to L10n.text(slot.titleKey, lang) }
    }
    val slotItems = remember(appState.shopItems, appState.ownedItemQuantities, selectedSlot) {
        appState.shopItems
            .filter { item ->
                item.kind == ShopItemKind.OUTFIT &&
                    (item.isAvailable || (appState.ownedItemQuantities[item.id] ?: 0) > 0) &&
                    PenguinOutfitMetadata.parse(item.metadataJSON)?.slot == selectedSlot
            }
            .sortedBy { it.sortOrder }
    }

    fun triggerReaction() {
        reactionJob?.cancel()
        previewAnimState = PenguinAnimState.HAPPY_BOUNCE
        reactionJob = scope.launch {
            delay(1600L)
            previewAnimState = PenguinAnimState.IDLE
        }
    }

    fun togglePreview(item: ShopItem) {
        val key = selectedSlot.rawValue
        val savedId = appState.penguinState.outfit[key]
        val next = previewOutfit.toMutableMap()
        PeelHaptics.selection(context)
        if (next[key] == item.id && savedId != item.id) {
            if (savedId != null) next[key] = savedId else next.remove(key)
        } else {
            next[key] = item.id
        }
        previewOutfit = next
        triggerReaction()
    }

    fun handleEquipOwned(item: ShopItem) {
        val next = previewOutfit.toMutableMap().apply { put(selectedSlot.rawValue, item.id) }
        previewOutfit = next
        PeelHaptics.soft(context)
        scope.launch { appStore.equipOutfit(selectedSlot, item.id) }
        triggerReaction()
    }

    fun handlePurchaseOutfit(item: ShopItem, quote: ItemPurchaseQuote) {
        if (isBuying) return
        if (quote.block == ItemPurchaseBlock.PRO_REQUIRED) {
            PeelHaptics.soft(context)
            callbacks.onOpenPaywall()
            return
        }
        if (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH) {
            PeelHaptics.soft(context)
            callbacks.onShowToast(
                L10n.text("shop.notEnoughFish", lang),
                UIStickerAsset.BADGE_FISH_COIN.key,
                null,
                null
            )
            return
        }
        isBuying = true
        scope.launch {
            val bought = appStore.purchaseShopItem(item, 1)
            if (bought) {
                appStore.equipOutfit(selectedSlot, item.id)
                previewOutfit = previewOutfit.toMutableMap().apply {
                    put(selectedSlot.rawValue, item.id)
                }
                PeelHaptics.celebrate(context)
                triggerReaction()
            }
            isBuying = false
        }
    }

    PenguinModalSheet(
        title = L10n.text("cottage.charm.dressUp", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 12.dp)
        ) {
            WardrobeTopBalanceBar(
                fishBalance = appState.fishBalance,
                lang = lang,
                onShareOutfit = {
                    PeelHaptics.soft(context)
                    onDismiss()
                    callbacks.onOpenShareCard(ShareCardKind.WEEK_OUTFIT, null, null)
                },
                onOpenLedger = callbacks.onOpenLedger
            )

            WardrobeLivePreviewStage(
                appState = appState,
                previewOutfit = previewOutfit,
                previewAnimState = previewAnimState,
                isPreviewingChanges = isPreviewingChanges,
                lang = lang,
                onTapPenguin = { triggerReaction() },
                onResetPreview = {
                    PeelHaptics.soft(context)
                    previewOutfit = appState.penguinState.outfit
                    previewAnimState = PenguinAnimState.IDLE
                }
            )

            ScrollablePillSegmentBar(
                selection = selectedSlot,
                items = slotTabs,
                onSelect = { selectedSlot = it }
            )

            val hasSlotEquipped = appState.penguinState.outfit[selectedSlot.rawValue] != null ||
                previewOutfit[selectedSlot.rawValue] != null
            if (hasSlotEquipped) {
                StitchedPillButton(
                    text = L10n.text("penguin.wardrobe.unequip", lang),
                    role = StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    onClick = {
                        val next = previewOutfit.toMutableMap().apply { remove(selectedSlot.rawValue) }
                        previewOutfit = next
                        scope.launch { appStore.unequipOutfit(selectedSlot) }
                        triggerReaction()
                    }
                )
            }

            WardrobeOutfitItemsList(
                slotItems = slotItems,
                selectedSlot = selectedSlot,
                appStore = appStore,
                appState = appState,
                previewOutfit = previewOutfit,
                isBuying = isBuying,
                lang = lang,
                onTogglePreview = ::togglePreview,
                onEquipOwned = ::handleEquipOwned,
                onPurchaseItem = ::handlePurchaseOutfit
            )
            Spacer(modifier = Modifier.height(10.dp))
        }
    }
}

@Composable
private fun WardrobeOutfitItemsList(
    slotItems: List<ShopItem>,
    selectedSlot: PenguinOutfitSlot,
    appStore: PeelAppStore,
    appState: PeelAppState,
    previewOutfit: Map<String, String>,
    isBuying: Boolean,
    lang: String,
    onTogglePreview: (ShopItem) -> Unit,
    onEquipOwned: (ShopItem) -> Unit,
    onPurchaseItem: (ShopItem, ItemPurchaseQuote) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (item in slotItems) {
            WardrobeOutfitRow(
                item = item,
                selectedSlot = selectedSlot,
                appStore = appStore,
                appState = appState,
                previewOutfit = previewOutfit,
                isBuying = isBuying,
                lang = lang,
                onTogglePreview = { onTogglePreview(item) },
                onEquipOwned = { onEquipOwned(item) },
                onPurchaseItem = { quote -> onPurchaseItem(item, quote) }
            )
        }
    }
}

@Composable
private fun WardrobeTopBalanceBar(
    fishBalance: Int,
    lang: String,
    onShareOutfit: () -> Unit,
    onOpenLedger: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier
                .defaultMinSize(minHeight = 36.dp)
                .clip(CircleShape)
                .background(colors.paperCream)
                .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), CircleShape)
                .clickable(onClick = onShareOutfit)
                .padding(horizontal = 12.dp, vertical = 7.dp)
        ) {
            Icon(
                imageVector = Icons.Default.Share,
                contentDescription = null,
                tint = colors.ink,
                modifier = Modifier.size(14.dp)
            )
            Text(
                text = L10n.text("cottage.profile.shareOutfit", lang),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1
            )
        }
        Spacer(modifier = Modifier.weight(1f))
        FishChip(amount = fishBalance, onClick = onOpenLedger)
    }
}

@Composable
private fun WardrobeLivePreviewStage(
    appState: PeelAppState,
    previewOutfit: Map<String, String>,
    previewAnimState: PenguinAnimState,
    isPreviewingChanges: Boolean,
    lang: String,
    onTapPenguin: () -> Unit,
    onResetPreview: () -> Unit
) {
    val colors = Palette.current
    val stageShape = RoundedCornerShape(18.dp)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 29,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(14.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                PreviewStageHeaderRow(
                    title = L10n.text("cottage.wardrobe.stageTitle", lang),
                    badgeText = L10n.text(
                        if (isPreviewingChanges) "cottage.wardrobe.previewBadge" else "cottage.wardrobe.currentBadge",
                        lang
                    ),
                    isPreviewingChanges = isPreviewingChanges,
                    resetLabel = L10n.text("world.decor.resetPreview", lang),
                    onReset = onResetPreview
                )

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(192.dp)
                        .clip(stageShape)
                        .background(
                            Brush.verticalGradient(
                                listOf(
                                    colors.butterSoft.copy(alpha = 0.42f),
                                    colors.sageSoft.copy(alpha = 0.32f)
                                )
                            )
                        )
                        .border(
                            width = if (isPreviewingChanges) 1.5.dp else 1.dp,
                            color = if (isPreviewingChanges) {
                                colors.lavender.copy(alpha = 0.85f)
                            } else {
                                colors.stitchLine.copy(alpha = 0.6f)
                            },
                            shape = stageShape
                        )
                ) {
                    Canvas(
                        modifier = Modifier
                            .size(width = 148.dp, height = 34.dp)
                            .offset(y = 60.dp)
                    ) {
                        drawOval(color = colors.sageSoft.copy(alpha = 0.75f))
                    }
                    InteractivePenguinView(
                        penguinState = appState.penguinState,
                        baseState = previewAnimState,
                        outfitSlotsOverride = previewOutfit,
                        stageOverride = appState.levelProgress.stage,
                        size = 134.dp,
                        showGroundShadow = true,
                        onTap = onTapPenguin,
                        modifier = Modifier.offset(y = 10.dp)
                    )
                }
            }
        }

        WashiTapeStrip(
            style = if (isPreviewingChanges) WashiTapeStyle.LAVENDER else WashiTapeStyle.SAGE_GRID,
            width = 92.dp,
            height = 18.dp,
            rotationDegrees = -1.6f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun PreviewStageHeaderRow(
    title: String,
    badgeText: String,
    isPreviewingChanges: Boolean,
    resetLabel: String,
    onReset: () -> Unit
) {
    val colors = Palette.current
    val dotColor = if (isPreviewingChanges) colors.lavender else colors.waxSage
    val pillBg = (if (isPreviewingChanges) colors.lavenderSoft else colors.sageSoft).copy(alpha = 0.78f)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = title,
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                modifier = Modifier
                    .clip(CircleShape)
                    .background(pillBg)
                    .border(0.85.dp, dotColor.copy(alpha = 0.55f), CircleShape)
                    .padding(horizontal = 9.dp, vertical = 4.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(dotColor)
                )
                Text(
                    text = badgeText,
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1
                )
            }
        }
        if (isPreviewingChanges) {
            Spacer(modifier = Modifier.width(8.dp))
            StitchedPillButton(
                text = resetLabel,
                onClick = onReset,
                role = StitchedPillRole.CREAM,
                compact = true
            )
        }
    }
}

@Composable
private fun WardrobeOutfitRow(
    item: ShopItem,
    selectedSlot: PenguinOutfitSlot,
    appStore: PeelAppStore,
    appState: PeelAppState,
    previewOutfit: Map<String, String>,
    isBuying: Boolean,
    lang: String,
    onTogglePreview: () -> Unit,
    onEquipOwned: () -> Unit,
    onPurchaseItem: (ItemPurchaseQuote) -> Unit
) {
    val colors = Palette.current
    val owned = (appState.ownedItemQuantities[item.id] ?: 0) > 0
    val equipped = appState.penguinState.outfit[selectedSlot.rawValue] == item.id
    val previewEquipped = previewOutfit[selectedSlot.rawValue] == item.id
    val isPreviewingThis = previewEquipped && !equipped
    val quote = remember(item, appState.isPro, appState.fishBalance, owned) {
        appStore.quoteItem(item, 1)
    }
    val unaffordable = !owned &&
        (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH)

    val rowFill = when {
        equipped -> colors.sageSoft.copy(alpha = 0.65f)
        isPreviewingThis -> colors.lavenderSoft.copy(alpha = 0.45f)
        else -> colors.paperCream
    }
    val rowBorder = when {
        equipped -> colors.waxSage
        isPreviewingThis -> colors.lavender.copy(alpha = 0.85f)
        else -> colors.stitchLine.copy(alpha = 0.6f)
    }
    val shape = RoundedCornerShape(18.dp)

    Column(
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(rowFill)
            .border(if (isPreviewingThis) 1.4.dp else 1.dp, rowBorder, shape)
            .padding(14.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
                .fillMaxWidth()
                .clickable(onClick = onTogglePreview)
        ) {
            StickerArtwork(assetKey = item.assetKey, size = 54.dp)
            Text(
                text = item.title(lang),
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
        }

        if (equipped) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 40.dp)
                    .clip(CircleShape)
                    .background(colors.sageSoft.copy(alpha = 0.85f))
                    .border(0.9.dp, colors.waxSage.copy(alpha = 0.55f), CircleShape)
            ) {
                Text(
                    text = L10n.text("penguin.equipped", lang),
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = colors.waxSage,
                    maxLines = 1
                )
            }
        } else if (owned) {
            StitchedPillButton(
                text = L10n.text("penguin.equip", lang),
                onClick = onEquipOwned,
                role = StitchedPillRole.SAGE,
                compact = true,
                fullWidth = true
            )
        } else {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StitchedPillButton(
                    text = L10n.text(
                        if (isPreviewingThis) "cottage.wardrobe.tryingOn" else "cottage.wardrobe.tryOn",
                        lang
                    ),
                    onClick = onTogglePreview,
                    role = if (isPreviewingThis) StitchedPillRole.WARM else StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    modifier = Modifier.weight(1f)
                )
                StitchedPillButton(
                    text = quote.totalPrice.toString(),
                    onClick = { onPurchaseItem(quote) },
                    role = if (unaffordable) StitchedPillRole.CREAM else StitchedPillRole.PRIMARY,
                    compact = true,
                    fullWidth = true,
                    enabled = !isBuying,
                    leadingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Composable
internal fun RoomDecorSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()

    var selectedSlot by remember { mutableStateOf(RoomSlot.WALLPAPER) }
    var previewLayout by remember { mutableStateOf(appState.penguinState.room) }
    var previewTargetId by remember { mutableStateOf<String?>(null) }
    var pipPreviewAnim by remember { mutableStateOf<PenguinAnimState?>(null) }
    var previewSpeech by remember { mutableStateOf<String?>(null) }
    var previewReactionJob by remember { mutableStateOf<Job?>(null) }
    var busyId by remember { mutableStateOf<String?>(null) }
    var previewLampBoost by remember { mutableStateOf(false) }
    var reactionTick by remember { mutableIntStateOf(0) }

    val isPreviewingChanges = previewLayout != appState.penguinState.room
    val bundles = remember(appState.shopItems) {
        appState.shopItems.filter { item ->
            item.kind == ShopItemKind.BUNDLE &&
                item.isAvailable &&
                RoomBundleMetadata.parse(item.metadataJSON)?.itemIDs?.any { it.startsWith("decor_") } == true
        }
    }
    val decorItems = remember(appState.shopItems, appState.ownedItemQuantities, selectedSlot) {
        appState.shopItems.filter { item ->
            val owned = (appState.ownedItemQuantities[item.id] ?: 0) > 0
            item.kind == ShopItemKind.DECOR &&
                resolveDecorSlot(item) == selectedSlot &&
                (item.isAvailable || owned)
        }
    }
    val slotTabs = remember(lang) {
        RoomSlot.entries.map { slot -> slot to L10n.text(slot.titleKey, lang) }
    }

    fun triggerPreviewReaction(showPreviewLine: Boolean) {
        previewReactionJob?.cancel()
        reactionTick += 1
        pipPreviewAnim = PenguinAnimState.HAPPY_BOUNCE
        previewSpeech = if (showPreviewLine) L10n.text("world.decor.previewSpeech", lang) else null
        previewReactionJob = scope.launch {
            delay(1800L)
            pipPreviewAnim = null
            previewSpeech = null
        }
    }

    fun isBundlePreviewed(bundle: ShopItem): Boolean {
        if (previewLayout == appState.penguinState.room) return false
        if (previewTargetId == bundle.id) return true
        val (appliedLayout, count) = RoomLayoutHelper.applyThemeSet(bundle, appState.shopItems, appState.penguinState.room)
        return count > 0 && previewLayout == appliedLayout
    }

    fun toggleBundlePreview(bundle: ShopItem) {
        if (isBundlePreviewed(bundle)) {
            PeelHaptics.soft(context)
            previewLayout = appState.penguinState.room
            previewTargetId = null
            previewSpeech = null
            pipPreviewAnim = null
            return
        }
        val (nextLayout, applied) = RoomLayoutHelper.applyThemeSet(bundle, appState.shopItems, appState.penguinState.room)
        if (applied > 0) {
            PeelHaptics.selection(context)
            previewLayout = nextLayout
            previewTargetId = bundle.id
            triggerPreviewReaction(showPreviewLine = nextLayout != appState.penguinState.room)
        }
    }

    fun toggleItemPreview(item: ShopItem) {
        val slot = resolveDecorSlot(item) ?: return
        val currentPreviewId = RoomLayoutHelper.equippedItem(previewLayout, slot)
        val savedId = RoomLayoutHelper.equippedItem(appState.penguinState.room, slot)
        PeelHaptics.selection(context)
        if (currentPreviewId == item.id && savedId != item.id) {
            previewLayout = RoomLayoutHelper.equip(previewLayout, slot, savedId)
            if (previewLayout == appState.penguinState.room) previewTargetId = null
        } else {
            previewLayout = RoomLayoutHelper.equip(previewLayout, slot, item.id)
            previewTargetId = item.id
        }
        triggerPreviewReaction(showPreviewLine = previewLayout != appState.penguinState.room)
    }

    suspend fun applyOwnedBundle(bundle: ShopItem) {
        val count = appStore.applyRoomThemeBundle(bundle)
        if (count > 0) {
            val (updated, _) = RoomLayoutHelper.applyThemeSet(
                bundle,
                appState.shopItems,
                appState.penguinState.room
            )
            previewLayout = updated
            previewTargetId = null
            PeelHaptics.celebrate(context)
            triggerPreviewReaction(showPreviewLine = false)
            callbacks.onShowToast(bundle.title(lang), bundle.assetKey, null, null)
        }
    }

    fun handleApplyBundle(bundle: ShopItem) {
        scope.launch { applyOwnedBundle(bundle) }
    }

    fun handleBuyBundle(bundle: ShopItem, quote: ItemPurchaseQuote) {
        if (busyId != null) return
        if (quote.block == ItemPurchaseBlock.PRO_REQUIRED) {
            PeelHaptics.soft(context)
            callbacks.onOpenPaywall()
            return
        }
        if (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH) {
            PeelHaptics.soft(context)
            callbacks.onShowToast(
                L10n.text("shop.notEnoughFish", lang),
                UIStickerAsset.BADGE_FISH_COIN.key,
                null,
                null
            )
            return
        }
        busyId = bundle.id
        scope.launch {
            val bought = appStore.purchaseShopItem(bundle, 1)
            busyId = null
            if (bought) applyOwnedBundle(bundle)
        }
    }

    fun handleToggleEquipItem(item: ShopItem, currentlyEquipped: Boolean) {
        val nextId = if (currentlyEquipped) "" else item.id
        previewLayout = RoomLayoutHelper.equip(previewLayout, selectedSlot, nextId)
        PeelHaptics.soft(context)
        scope.launch { appStore.equipRoomDecor(selectedSlot, nextId) }
        triggerPreviewReaction(showPreviewLine = false)
    }

    fun handleBuyDecorItem(item: ShopItem, quote: ItemPurchaseQuote) {
        if (busyId != null) return
        if (quote.block == ItemPurchaseBlock.PRO_REQUIRED) {
            PeelHaptics.soft(context)
            callbacks.onOpenPaywall()
            return
        }
        if (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH) {
            PeelHaptics.soft(context)
            callbacks.onShowToast(
                L10n.text("shop.notEnoughFish", lang),
                UIStickerAsset.BADGE_FISH_COIN.key,
                null,
                null
            )
            return
        }
        busyId = item.id
        scope.launch {
            val bought = appStore.purchaseShopItem(item, 1)
            busyId = null
            if (bought) {
                appStore.equipRoomDecor(selectedSlot, item.id)
                previewLayout = RoomLayoutHelper.equip(appState.penguinState.room, selectedSlot, item.id)
                previewTargetId = null
                PeelHaptics.celebrate(context)
                triggerPreviewReaction(showPreviewLine = false)
            }
        }
    }

    PenguinModalSheet(
        title = L10n.text("world.decor.title", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 12.dp)
        ) {
            DecorBalanceHeaderBar(
                fishBalance = appState.fishBalance,
                lang = lang,
                onOpenLedger = callbacks.onOpenLedger
            )

            DecorLivePreviewStage(
                appState = appState,
                previewLayout = previewLayout,
                pipPreviewAnim = pipPreviewAnim,
                previewSpeech = previewSpeech,
                isPreviewingChanges = isPreviewingChanges,
                previewLampBoost = previewLampBoost,
                reactionTick = reactionTick,
                lang = lang,
                onTapLamp = { previewLampBoost = !previewLampBoost },
                onTapPenguin = { triggerPreviewReaction(showPreviewLine = isPreviewingChanges) },
                onResetPreview = {
                    PeelHaptics.soft(context)
                    previewLayout = appState.penguinState.room
                    previewTargetId = null
                    previewSpeech = null
                    pipPreviewAnim = null
                }
            )

            DecorBundlesSection(
                bundles = bundles,
                appStore = appStore,
                appState = appState,
                busyId = busyId,
                lang = lang,
                isBundlePreviewed = ::isBundlePreviewed,
                onTogglePreview = ::toggleBundlePreview,
                onApplyBundle = ::handleApplyBundle,
                onBuyBundle = ::handleBuyBundle
            )

            Text(
                text = L10n.text("world.decor.items", lang),
                style = PeelTypography.sectionTitle,
                color = colors.ink
            )

            ScrollablePillSegmentBar(
                selection = selectedSlot,
                items = slotTabs,
                onSelect = { selectedSlot = it }
            )

            DecorSlotItemsGrid(
                decorItems = decorItems,
                selectedSlot = selectedSlot,
                appStore = appStore,
                appState = appState,
                previewLayout = previewLayout,
                busyId = busyId,
                lang = lang,
                onTogglePreview = ::toggleItemPreview,
                onToggleEquip = ::handleToggleEquipItem,
                onBuyDecor = ::handleBuyDecorItem
            )
            Spacer(modifier = Modifier.height(12.dp))
        }
    }
}

@Composable
private fun DecorBundlesSection(
    bundles: List<ShopItem>,
    appStore: PeelAppStore,
    appState: PeelAppState,
    busyId: String?,
    lang: String,
    isBundlePreviewed: (ShopItem) -> Boolean,
    onTogglePreview: (ShopItem) -> Unit,
    onApplyBundle: (ShopItem) -> Unit,
    onBuyBundle: (ShopItem, ItemPurchaseQuote) -> Unit
) {
    if (bundles.isEmpty()) return
    val colors = Palette.current
    Text(
        text = L10n.text("world.decor.sets", lang),
        style = PeelTypography.sectionTitle,
        color = colors.ink
    )
    bundles.forEachIndexed { index, bundle ->
        DecorBundleCard(
            bundle = bundle,
            seed = 31 + index * 7,
            appStore = appStore,
            appState = appState,
            isPreviewed = isBundlePreviewed(bundle),
            busyId = busyId,
            lang = lang,
            onTogglePreview = { onTogglePreview(bundle) },
            onApplyBundle = { onApplyBundle(bundle) },
            onBuyBundle = { quote -> onBuyBundle(bundle, quote) }
        )
    }
}

@Composable
private fun DecorSlotItemsGrid(
    decorItems: List<ShopItem>,
    selectedSlot: RoomSlot,
    appStore: PeelAppStore,
    appState: PeelAppState,
    previewLayout: PenguinRoomLayout,
    busyId: String?,
    lang: String,
    onTogglePreview: (ShopItem) -> Unit,
    onToggleEquip: (ShopItem, Boolean) -> Unit,
    onBuyDecor: (ShopItem, ItemPurchaseQuote) -> Unit
) {
    if (decorItems.isEmpty()) {
        KeepsakeEmptyCard(lang = lang)
        return
    }
    val rows = remember(decorItems) { decorItems.chunked(2) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        rows.forEachIndexed { rowIdx, pair ->
            DecorSlotItemsGridRow(
                rowIdx = rowIdx,
                pair = pair,
                selectedSlot = selectedSlot,
                appStore = appStore,
                appState = appState,
                previewLayout = previewLayout,
                busyId = busyId,
                lang = lang,
                onTogglePreview = onTogglePreview,
                onToggleEquip = onToggleEquip,
                onBuyDecor = onBuyDecor
            )
        }
    }
}

@Composable
private fun DecorSlotItemsGridRow(
    rowIdx: Int,
    pair: List<ShopItem>,
    selectedSlot: RoomSlot,
    appStore: PeelAppStore,
    appState: PeelAppState,
    previewLayout: PenguinRoomLayout,
    busyId: String?,
    lang: String,
    onTogglePreview: (ShopItem) -> Unit,
    onToggleEquip: (ShopItem, Boolean) -> Unit,
    onBuyDecor: (ShopItem, ItemPurchaseQuote) -> Unit
) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        pair.forEachIndexed { colIdx, item ->
            DecorItemCard(
                item = item,
                selectedSlot = selectedSlot,
                seed = 61 + (rowIdx * 2 + colIdx) * 5,
                appStore = appStore,
                appState = appState,
                previewLayout = previewLayout,
                busyId = busyId,
                lang = lang,
                onTogglePreview = { onTogglePreview(item) },
                onToggleEquip = { equipped -> onToggleEquip(item, equipped) },
                onBuyDecor = { quote -> onBuyDecor(item, quote) },
                modifier = Modifier.weight(1f)
            )
        }
        if (pair.size == 1) {
            Spacer(modifier = Modifier.weight(1f))
        }
    }
}

private fun resolveDecorSlot(item: ShopItem): RoomSlot? =
    RoomDecorMetadata.parse(item.metadataJSON)?.resolvedSlot
        ?: if (item.id == "pro_monthly_gift_item" || item.id == "item_aurora_snow_charm") {
            RoomSlot.KEEPSAKE
        } else {
            null
        }

@Composable
private fun DecorBalanceHeaderBar(
    fishBalance: Int,
    lang: String,
    onOpenLedger: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .clip(CircleShape)
            .background(colors.paperCream.copy(alpha = 0.92f))
            .border(1.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
            .padding(horizontal = 14.dp, vertical = 4.dp)
    ) {
        Text(
            text = L10n.text("cottage.balanceLabel", lang),
            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            maxLines = 1
        )
        Spacer(modifier = Modifier.weight(1f))
        FishChip(amount = fishBalance, onClick = onOpenLedger)
    }
}

@Composable
private fun DecorLivePreviewStage(
    appState: PeelAppState,
    previewLayout: PenguinRoomLayout,
    pipPreviewAnim: PenguinAnimState?,
    previewSpeech: String?,
    isPreviewingChanges: Boolean,
    previewLampBoost: Boolean,
    reactionTick: Int,
    lang: String,
    onTapLamp: () -> Unit,
    onTapPenguin: () -> Unit,
    onResetPreview: () -> Unit
) {
    val colors = Palette.current
    val stageShape = RoundedCornerShape(18.dp)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 19,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                PreviewStageHeaderRow(
                    title = L10n.text("world.decor.previewStageTitle", lang),
                    badgeText = L10n.text(
                        if (isPreviewingChanges) "world.decor.previewBadge" else "world.decor.currentBadge",
                        lang
                    ),
                    isPreviewingChanges = isPreviewingChanges,
                    resetLabel = L10n.text("world.decor.resetPreview", lang),
                    onReset = onResetPreview
                )

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(228.dp)
                        .shadow(4.dp, stageShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                        .clip(stageShape)
                        .border(
                            width = if (isPreviewingChanges) 1.6.dp else 1.dp,
                            color = if (isPreviewingChanges) {
                                colors.lavender.copy(alpha = 0.85f)
                            } else {
                                colors.stitchLine.copy(alpha = 0.65f)
                            },
                            shape = stageShape
                        )
                ) {
                    RoomSceneContent(
                        layout = previewLayout,
                        penguinState = appState.penguinState,
                        fullnessTier = appState.fullnessTier,
                        latestMoodStickerId = "stk_mood_happy",
                        recentMonthMoodIds = listOf("stk_mood_happy", "stk_mood_star", "stk_mood_cozy"),
                        hasUnreadMail = false,
                        visitingFriend = null,
                        isPreviewStage = true,
                        isOccluded = false,
                        topContentInset = 8.dp,
                        lampBoost = previewLampBoost,
                        overrideAnimState = pipPreviewAnim,
                        activeSpeechLine = previewSpeech,
                        floatingPillText = null,
                        floatingPillIsGolden = false,
                        floatingPillIsFeedNudge = false,
                        onTapFloatingPill = null,
                        onTapLamp = onTapLamp,
                        onTapDoor = {},
                        onTapShelfJar = {},
                        onTapDesk = {},
                        onTapVisitingFriend = {},
                        onTapAdventurePenguin = {},
                        onTapPenguin = onTapPenguin,
                        onPetPenguinTick = {},
                        onDropPenguin = {},
                        timeTick = reactionTick,
                        modifier = Modifier.fillMaxSize()
                    )
                }
            }
        }

        WashiTapeStrip(
            style = if (isPreviewingChanges) WashiTapeStyle.LAVENDER else WashiTapeStyle.SAGE_GRID,
            width = 96.dp,
            height = 18.dp,
            rotationDegrees = -1.8f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun DecorBundleCard(
    bundle: ShopItem,
    seed: Int,
    appStore: PeelAppStore,
    appState: PeelAppState,
    isPreviewed: Boolean,
    busyId: String?,
    lang: String,
    onTogglePreview: () -> Unit,
    onApplyBundle: () -> Unit,
    onBuyBundle: (ItemPurchaseQuote) -> Unit
) {
    val colors = Palette.current
    val owned = (appState.ownedItemQuantities[bundle.id] ?: 0) > 0
    val childCount = remember(bundle) {
        RoomBundleMetadata.parse(bundle.metadataJSON)?.itemIDs?.size ?: 0
    }
    val quote = remember(bundle, appState.isPro, appState.fishBalance, owned) {
        appStore.quoteItem(bundle, 1)
    }
    val unaffordable = !owned &&
        (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH)

    DeckledPaperCard(
        seed = seed,
        containerColor = if (isPreviewed) colors.lavenderSoft.copy(alpha = 0.45f) else colors.paperCream,
        contentPadding = PaddingValues(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onTogglePreview)
            ) {
                StickerArtwork(assetKey = bundle.assetKey, size = 58.dp)
                Column(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        AssetCategoryBadge(
                            kind = AssetCategoryKind.BUNDLE,
                            compact = true,
                            languageCode = lang
                        )
                        if (childCount > 0) {
                            Text(
                                text = L10n.format("badge.bundle.count", lang, childCount),
                                style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.SemiBold),
                                color = colors.inkSecondary,
                                maxLines = 1
                            )
                        }
                    }
                    Text(
                        text = bundle.title(lang),
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StitchedPillButton(
                    text = L10n.text(
                        if (isPreviewed) "world.decor.previewingBtn" else "world.decor.tryPreview",
                        lang
                    ),
                    onClick = onTogglePreview,
                    role = if (isPreviewed) StitchedPillRole.WARM else StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    modifier = Modifier.weight(1f)
                )
                if (owned) {
                    StitchedPillButton(
                        text = L10n.text("world.decor.applySet", lang),
                        onClick = onApplyBundle,
                        role = StitchedPillRole.SAGE,
                        compact = true,
                        fullWidth = true,
                        modifier = Modifier.weight(1f)
                    )
                } else {
                    StitchedPillButton(
                        text = quote.unitPrice.toString(),
                        onClick = { onBuyBundle(quote) },
                        role = if (unaffordable) StitchedPillRole.CREAM else StitchedPillRole.PRIMARY,
                        compact = true,
                        fullWidth = true,
                        enabled = busyId == null,
                        leadingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
        }
    }
}

@Composable
private fun KeepsakeEmptyCard(lang: String) {
    val colors = Palette.current
    DeckledPaperCard(
        seed = 59,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 18.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            StickerArtwork(assetKey = "stk_item_gacha_box", size = 44.dp)
            Text(
                text = L10n.text("world.decor.keepsakeEmpty", lang),
                style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.Medium),
                color = colors.inkSecondary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun DecorItemCard(
    item: ShopItem,
    selectedSlot: RoomSlot,
    seed: Int,
    appStore: PeelAppStore,
    appState: PeelAppState,
    previewLayout: PenguinRoomLayout,
    busyId: String?,
    lang: String,
    onTogglePreview: () -> Unit,
    onToggleEquip: (currentlyEquipped: Boolean) -> Unit,
    onBuyDecor: (ItemPurchaseQuote) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val owned = (appState.ownedItemQuantities[item.id] ?: 0) > 0
    val equipped = RoomLayoutHelper.equippedItem(appState.penguinState.room, selectedSlot) == item.id
    val previewEquipped = RoomLayoutHelper.equippedItem(previewLayout, selectedSlot) == item.id
    val isPreviewingThis = previewEquipped && !equipped
    val quote = remember(item, appState.isPro, appState.fishBalance, owned) {
        appStore.quoteItem(item, 1)
    }
    val unaffordable = !owned &&
        (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH)

    val cardFill = when {
        equipped -> colors.sageSoft.copy(alpha = 0.62f)
        isPreviewingThis -> colors.butterSoft.copy(alpha = 0.72f)
        else -> colors.paperCream
    }

    DeckledPaperCard(
        seed = seed,
        containerColor = cardFill,
        contentPadding = PaddingValues(12.dp),
        modifier = modifier
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onTogglePreview)
            ) {
                StickerArtwork(assetKey = item.assetKey, size = 64.dp)
                Text(
                    text = item.title(lang),
                    style = PeelTypography.cardTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.defaultMinSize(minHeight = 36.dp)
                )
            }

            if (owned) {
                StitchedPillButton(
                    text = L10n.text(if (equipped) "world.decor.remove" else "world.decor.equip", lang),
                    onClick = { onToggleEquip(equipped) },
                    role = if (equipped) StitchedPillRole.CREAM else StitchedPillRole.SAGE,
                    compact = true,
                    fullWidth = true
                )
            } else {
                StitchedPillButton(
                    text = L10n.text(
                        if (isPreviewingThis) "world.decor.previewingBtn" else "world.decor.tryPreview",
                        lang
                    ),
                    onClick = onTogglePreview,
                    role = if (isPreviewingThis) StitchedPillRole.WARM else StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true
                )
                StitchedPillButton(
                    text = quote.unitPrice.toString(),
                    onClick = { onBuyDecor(quote) },
                    role = if (unaffordable) StitchedPillRole.CREAM else StitchedPillRole.PRIMARY,
                    compact = true,
                    fullWidth = true,
                    enabled = busyId == null,
                    leadingSticker = UIStickerAsset.BADGE_FISH_COIN.key
                )
            }
        }
    }
}
