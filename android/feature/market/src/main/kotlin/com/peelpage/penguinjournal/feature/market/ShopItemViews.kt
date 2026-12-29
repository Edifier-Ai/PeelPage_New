package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryBadge
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryKind
import com.peelpage.penguinjournal.core.designsystem.component.CompactRewardChip
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseBlock
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.pricing.ProPerks
import com.peelpage.penguinjournal.core.domain.pricing.SalePricing
import com.peelpage.penguinjournal.core.domain.world.RoomBundleMetadata
import kotlinx.coroutines.launch
import kotlin.math.max

private val directConsumableIds = setOf(
    "item_energy_bento",
    "item_affection_musicbox",
    "item_adventure_compass",
    "item_gacha_voucher"
)

@Composable
internal fun ProMonthlyPerksCard(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    var claiming by remember { mutableStateOf(false) }

    val currentMonthKey = remember {
        DateKeys.month(DateKeys.day(System.currentTimeMillis()))
    }
    val canClaim = ProPerks.canClaimMonthlyGift(
        isPro = appState.isPro,
        monthKey = currentMonthKey,
        claimedMonths = appState.claimedProPerkMonths
    )

    fun handleClaimPerks() {
        if (claiming) return
        claiming = true
        scope.launch {
            val ok = appStore.claimProMonthlyPerks()
            claiming = false
            if (ok) {
                PeelHaptics.celebrate(context)
                SoundPlayer.play(EditorSFX.CHIME)
                callbacks.onShowToast(
                    L10n.text("progress.shop.proPerks.success", lang),
                    UIStickerAsset.BADGE_PRO_CROWN.key,
                    null,
                    null
                )
            }
        }
    }

    Box(modifier = modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 19,
            contentPadding = PaddingValues(16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 22.dp)
                    Text(
                        text = L10n.text("progress.shop.proPerks.title", lang),
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Text(
                    text = L10n.text("progress.shop.proPerks.body", lang),
                    style = PeelTypography.caption(),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )

                if (canClaim) {
                    StitchedPillButton(
                        text = L10n.text("progress.shop.proPerks.claim", lang),
                        onClick = ::handleClaimPerks,
                        role = StitchedPillRole.PRIMARY,
                        compact = true,
                        enabled = !claiming
                    )
                } else {
                    Text(
                        text = L10n.text("progress.shop.proPerks.claimed", lang),
                        style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                        color = colors.waxSage
                    )
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.LAVENDER,
            width = 72.dp,
            height = 18.dp,
            rotationDegrees = 2f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
internal fun ShopItemCard(
    item: ShopItem,
    appStore: PeelAppStore,
    appState: PeelAppState,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val owned = appState.ownedItemQuantities[item.id] ?: 0
    val bundleQuote = remember(item, appState.isPro, appState.fishBalance, appState.ownedItemQuantities) {
        if (item.kind == ShopItemKind.BUNDLE && !item.stackable) appStore.bundleQuote(item) else null
    }
    val quote = remember(item, appState.isPro, appState.fishBalance, owned, bundleQuote) {
        bundleQuote?.quote ?: appStore.quoteItem(item, 1)
    }
    val basePrice = bundleQuote?.originalUnitPrice ?: if (appState.isPro) item.proPriceFish else item.regularPriceFish
    val nowMillis = System.currentTimeMillis()
    val hasBundleDeduction = bundleQuote != null && bundleQuote.ownedChildCount > 0 && quote.unitPrice < basePrice
    val onSale = SalePricing.isSaleActive(
        salePriceFish = item.salePriceFish,
        saleUntilEpochMillis = item.saleUntilEpochMillis,
        regularOrProBase = basePrice,
        nowEpochMillis = nowMillis
    ) || hasBundleDeduction
    val cardShape = RoundedCornerShape(16.dp)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .shadow(4.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(cardShape)
            .background(colors.paperCream)
            .drawBehind {
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.75f),
                    cornerRadius = CornerRadius(16.dp.toPx(), 16.dp.toPx()),
                    style = Stroke(
                        width = 1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            .clickable {
                PeelHaptics.soft(context)
                onClick()
            }
            .padding(10.dp)
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            val categoryKind = remember(item) { AssetCategoryKind.from(item) }
            val bundleChildCount = remember(item) {
                if (item.kind == ShopItemKind.BUNDLE) {
                    RoomBundleMetadata.parse(item.metadataJSON)?.itemIDs?.size ?: 0
                } else {
                    0
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(88.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(colors.elevated.copy(alpha = 0.65f))
            ) {
                StickerArtwork(
                    assetKey = item.assetKey,
                    size = 64.dp,
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(top = 10.dp)
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(5.dp)
                ) {
                    AssetCategoryBadge(kind = categoryKind, compact = true, languageCode = lang)
                    if (bundleChildCount > 0) {
                        Text(
                            text = L10n.format("badge.bundle.count", lang, bundleChildCount),
                            style = PeelTypography.body(sizeSp = 9.5f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary,
                            maxLines = 1
                        )
                    }
                }
            }

            Text(
                text = item.title(lang),
                style = PeelTypography.handwritten(15f).copy(lineHeight = 18.5.sp),
                color = colors.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 37.dp)
            )

            ShopItemCardPriceRow(
                item = item,
                owned = if (quote.status == "already_owned") max(1, owned) else owned,
                unitPrice = quote.unitPrice,
                basePrice = basePrice,
                onSale = onSale,
                isPro = appState.isPro,
                languageCode = lang
            )
        }

        if (onSale) {
            Text(
                text = L10n.text("progress.shop.sale", lang),
                style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.Bold),
                color = colors.stickerWhite,
                maxLines = 1,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .clip(CircleShape)
                    .background(colors.coral)
                    .padding(horizontal = 7.dp, vertical = 3.dp)
            )
        }
    }
}

@Composable
private fun ShopItemCardPriceRow(
    item: ShopItem,
    owned: Int,
    unitPrice: Int,
    basePrice: Int,
    onSale: Boolean,
    isPro: Boolean,
    languageCode: String
) {
    val colors = Palette.current
    val nonStackableOwned = !item.stackable && owned >= 1

    if (nonStackableOwned) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = null,
                tint = colors.waxSage,
                modifier = Modifier.size(14.dp)
            )
            Text(
                text = L10n.text("editor.owned", languageCode),
                style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                color = colors.waxSage,
                maxLines = 1
            )
        }
        return
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 15.dp)
        Text(
            text = if (unitPrice == 0) L10n.text("shop.free", languageCode) else unitPrice.toString(),
            style = PeelTypography.fishDigits.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
            color = if (onSale) colors.coral else colors.ink,
            maxLines = 1
        )
        if (onSale) {
            Text(
                text = basePrice.toString(),
                style = PeelTypography.fishDigits.copy(
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Normal,
                    textDecoration = TextDecoration.LineThrough
                ),
                color = colors.inkTertiary,
                maxLines = 1
            )
        }
        Spacer(modifier = Modifier.weight(1f))
        ShopItemTrailingTag(
            item = item,
            owned = owned,
            isPro = isPro,
            onSale = onSale
        )
    }
}

@Composable
private fun ShopItemTrailingTag(
    item: ShopItem,
    owned: Int,
    isPro: Boolean,
    onSale: Boolean
) {
    val colors = Palette.current
    val showProPriceTag = !isPro && !onSale && (item.isProExclusive || item.proPriceFish < item.regularPriceFish)

    if (item.stackable && owned > 0) {
        Text(
            text = "×$owned",
            style = PeelTypography.fishDigits.copy(fontSize = 11.sp, fontWeight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            maxLines = 1,
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.elevated)
                .padding(horizontal = 6.dp, vertical = 1.5.dp)
        )
    } else if (showProPriceTag) {
        val tagText = if (item.isProExclusive) "Pro" else "Pro ${item.proPriceFish}"
        Text(
            text = tagText,
            style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1,
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.lavenderSoft)
                .border(BorderStroke(0.8.dp, colors.lavender.copy(alpha = 0.65f)), CircleShape)
                .padding(horizontal = 6.dp, vertical = 1.5.dp)
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ShopItemDetailSheet(
    item: ShopItem,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    onJumpToGacha: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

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
                title = item.title(lang),
                closeLabel = L10n.text("common.close", lang),
                onClose = onDismiss
            )

            ShopItemDetailSheetBody(
                item = item,
                appStore = appStore,
                appState = appState,
                callbacks = callbacks,
                onDismiss = onDismiss,
                onJumpToGacha = onJumpToGacha
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ShopItemDetailSheetBody(
    item: ShopItem,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    onJumpToGacha: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    var working by remember { mutableStateOf(false) }

    val owned = appState.ownedItemQuantities[item.id] ?: 0
    val bundleQuote = remember(item, appState.isPro, appState.fishBalance, appState.ownedItemQuantities) {
        if (item.kind == ShopItemKind.BUNDLE && !item.stackable) appStore.bundleQuote(item) else null
    }
    val quote = remember(item, appState.isPro, appState.fishBalance, owned, bundleQuote) {
        bundleQuote?.quote ?: appStore.quoteItem(item, 1)
    }
    val basePrice = bundleQuote?.originalUnitPrice ?: if (appState.isPro) item.proPriceFish else item.regularPriceFish
    val nowMillis = System.currentTimeMillis()
    val onSale = SalePricing.isSaleActive(
        salePriceFish = item.salePriceFish,
        saleUntilEpochMillis = item.saleUntilEpochMillis,
        regularOrProBase = basePrice,
        nowEpochMillis = nowMillis
    )
    val remainingSale = item.saleUntilEpochMillis?.let { SalePricing.remainingText(it, nowMillis) }
    val detailText = item.detail(lang)

    fun handleUseConsumable() {
        if (item.id == "item_gacha_voucher") {
            onDismiss()
            onJumpToGacha()
            return
        }
        if (working) return
        working = true
        scope.launch {
            val toastKey = appStore.useConsumableItem(item.id)
            working = false
            if (toastKey == "shopv2.item.compassIdle") {
                PeelHaptics.soft(context)
                callbacks.onShowToast(L10n.text(toastKey, lang), item.assetKey, null, null)
            } else if (toastKey != null) {
                PeelHaptics.celebrate(context)
                SoundPlayer.play(EditorSFX.CHIME)
                callbacks.onShowToast(L10n.text(toastKey, lang), item.assetKey, null, null)
                onDismiss()
            }
        }
    }

    fun handleConfirmPurchase() {
        if (working) return
        working = true
        scope.launch {
            val ok = appStore.purchaseShopItem(item, 1)
            working = false
            if (ok) {
                PeelHaptics.celebrate(context)
                SoundPlayer.play(EditorSFX.CHIME)
                callbacks.onShowToast(L10n.text("shop.success", lang), item.assetKey, null, null)
                onDismiss()
            } else {
                callbacks.onShowToast(
                    L10n.text("shop.notEnoughFish", lang),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            }
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(16.dp),
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp)
    ) {
        val categoryKind = remember(item) { AssetCategoryKind.from(item) }
        val slotTitleKey = remember(item) { AssetCategoryKind.slotTitleKey(item) }
        val bundleChildren = remember(item, appState.shopItems) {
            if (item.kind != ShopItemKind.BUNDLE) {
                emptyList()
            } else {
                val ids = RoomBundleMetadata.parse(item.metadataJSON)?.itemIDs.orEmpty()
                ids.mapNotNull { cid -> appState.shopItems.firstOrNull { it.id == cid } }
            }
        }

        DeckledPaperCard(
            seed = 29,
            contentPadding = PaddingValues(16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    AssetCategoryBadge(kind = categoryKind, compact = false, languageCode = lang)
                    if (slotTitleKey != null) {
                        Text(
                            text = L10n.text(slotTitleKey, lang),
                            style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(colors.elevated)
                                .border(0.85.dp, colors.stitchLine.copy(alpha = 0.55f), CircleShape)
                                .padding(horizontal = 8.dp, vertical = 3.5.dp)
                        )
                    } else if (bundleChildren.isNotEmpty()) {
                        Text(
                            text = L10n.format("badge.bundle.count", lang, bundleChildren.size),
                            style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(colors.elevated)
                                .border(0.85.dp, colors.stitchLine.copy(alpha = 0.55f), CircleShape)
                                .padding(horizontal = 8.dp, vertical = 3.5.dp)
                        )
                    }
                    Spacer(modifier = Modifier.weight(1f))
                }
                StickerArtwork(assetKey = item.assetKey, size = 120.dp)
            }
        }

        if (bundleChildren.isNotEmpty()) {
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("badge.bundle.includes", lang),
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Bold),
                    color = colors.ink
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    for (child in bundleChildren) {
                        CompactRewardChip(
                            assetKey = child.assetKey,
                            kind = AssetCategoryKind.from(child),
                            label = child.title(lang),
                            owned = (appState.ownedItemQuantities[child.id] ?: 0) > 0,
                            languageCode = lang
                        )
                    }
                }
            }
        }

        if (onSale && remainingSale != null) {
            SaleCountdownRow(remainingText = remainingSale, languageCode = lang)
        }

        if (bundleQuote != null && bundleQuote.ownedChildCount > 0 && quote.status != "already_owned") {
            val savedFish = max(0, bundleQuote.originalUnitPrice - quote.totalPrice)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.sageSoft)
                    .border(0.9.dp, colors.waxSage.copy(alpha = 0.55f), CircleShape)
                    .padding(horizontal = 10.dp, vertical = 5.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.CheckCircle,
                    contentDescription = null,
                    tint = colors.waxSage,
                    modifier = Modifier.size(14.dp)
                )
                Text(
                    text = L10n.format("bundle.ownedDeduction", lang, bundleQuote.ownedChildCount, savedFish),
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        DualPriceComparisonRow(
            regularPriceFish = item.regularPriceFish,
            proPriceFish = item.proPriceFish,
            isProExclusive = item.isProExclusive,
            isUserPro = appState.isPro,
            languageCode = lang,
            onOpenPaywall = callbacks.onOpenPaywall
        )

        if (detailText.isNotBlank()) {
            Text(
                text = detailText,
                style = PeelTypography.body(),
                color = colors.inkSecondary
            )
        }

        if (item.stackable && owned > 0) {
            OwnedConsumableActionSection(
                item = item,
                owned = owned,
                working = working,
                languageCode = lang,
                onUseConsumable = ::handleUseConsumable
            )
        }

        ShopItemPurchaseActionSection(
            quoteStatus = quote.status,
            quoteBlock = quote.block,
            totalPrice = quote.totalPrice,
            fishBalance = appState.fishBalance,
            working = working,
            languageCode = lang,
            onOpenPaywall = callbacks.onOpenPaywall,
            onShowInsufficientFish = {
                PeelHaptics.soft(context)
                val shortfall = max(1, quote.totalPrice - appState.fishBalance)
                onDismiss()
                callbacks.onRequestShortfallSheet(shortfall)
            },
            onConfirmPurchase = ::handleConfirmPurchase
        )

        Spacer(modifier = Modifier.height(12.dp))
    }
}

@Composable
private fun SaleCountdownRow(
    remainingText: String,
    languageCode: String
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Text(
            text = L10n.text("progress.shop.sale", languageCode),
            style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.Bold),
            color = colors.stickerWhite,
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.coral)
                .padding(horizontal = 8.dp, vertical = 3.dp)
        )
        Text(
            text = L10n.format("progress.shop.saleEnds", languageCode, remainingText),
            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
            color = colors.coral
        )
    }
}

@Composable
private fun OwnedConsumableActionSection(
    item: ShopItem,
    owned: Int,
    working: Boolean,
    languageCode: String,
    onUseConsumable: () -> Unit
) {
    val colors = Palette.current
    val canUseDirectly = item.id in directConsumableIds

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            text = L10n.format("progress.shop.ownedCount", languageCode, owned),
            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
            color = colors.waxSage
        )
        if (canUseDirectly) {
            val useLabel = if (item.id == "item_gacha_voucher") {
                L10n.text("shopv2.item.useVoucher", languageCode)
            } else {
                L10n.text("shopv2.item.useNow", languageCode)
            }
            StitchedPillButton(
                text = useLabel,
                onClick = onUseConsumable,
                role = StitchedPillRole.SAGE,
                fullWidth = true,
                enabled = !working
            )
        }
    }
}

@Composable
private fun ShopItemPurchaseActionSection(
    quoteStatus: String,
    quoteBlock: ItemPurchaseBlock?,
    totalPrice: Int,
    fishBalance: Int,
    working: Boolean,
    languageCode: String,
    onOpenPaywall: () -> Unit,
    onShowInsufficientFish: () -> Unit,
    onConfirmPurchase: () -> Unit
) {
    val colors = Palette.current

    when {
        quoteStatus == "already_owned" -> {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.CheckCircle,
                    contentDescription = null,
                    tint = colors.waxSage,
                    modifier = Modifier.size(22.dp)
                )
                Text(
                    text = L10n.text("editor.owned", languageCode),
                    style = PeelTypography.cardTitle,
                    color = colors.waxSage
                )
            }
        }
        quoteBlock == ItemPurchaseBlock.MAX_OWNED_REACHED -> {
            Text(
                text = L10n.text("progress.shop.maxed", languageCode),
                style = PeelTypography.cardTitle,
                color = colors.waxSage
            )
        }
        quoteBlock == ItemPurchaseBlock.PRO_REQUIRED -> {
            StitchedPillButton(
                text = L10n.text("shop.exclusive", languageCode),
                onClick = onOpenPaywall,
                role = StitchedPillRole.PRIMARY,
                fullWidth = true
            )
        }
        else -> {
            val unaffordable = fishBalance < totalPrice || quoteBlock == ItemPurchaseBlock.INSUFFICIENT_FISH
            val buttonLabel = if (totalPrice == 0) {
                L10n.text("shop.free", languageCode)
            } else {
                L10n.format("progress.shop.buyCount", languageCode, totalPrice)
            }
            StitchedPillButton(
                text = buttonLabel,
                onClick = {
                    if (unaffordable) {
                        onShowInsufficientFish()
                    } else {
                        onConfirmPurchase()
                    }
                },
                role = if (unaffordable) StitchedPillRole.CREAM else StitchedPillRole.PRIMARY,
                fullWidth = true,
                enabled = !working
            )
        }
    }
}
