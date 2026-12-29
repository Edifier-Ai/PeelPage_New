package com.peelpage.penguinjournal.feature.market

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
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
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.pricing.PurchaseBlock
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

private const val UNBOX_POUCH_ANCHOR = "unboxPouchCenter"
private const val UNBOX_RIP_THRESHOLD = 0.72f

@Composable
internal fun ShopStickerPackCard(
    pack: StickerPack,
    owned: Boolean,
    languageCode: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val packetBitmap = remember(context) { AssetBitmapCache.load(context, "obj_sticker_packet") }
    val hasProDiscount = pack.proPriceFish < pack.regularPriceFish
    val showProRibbon = !owned && (pack.isProExclusive || hasProDiscount)
    val cardShape = RoundedCornerShape(12.dp)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .clickable {
                PeelHaptics.soft(context)
                onClick()
            }
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(148.dp)
                .shadow(5.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(cardShape)
        ) {
            if (packetBitmap != null) {
                Image(
                    bitmap = packetBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.FillBounds,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(colors.kraft)
                        .border(BorderStroke(1.dp, colors.woodDark.copy(alpha = 0.5f)), cardShape)
                )
            }

            PackCardForeground(
                pack = pack,
                showProRibbon = showProRibbon,
                languageCode = languageCode
            )
        }

        PackCardPriceOverlay(
            pack = pack,
            owned = owned,
            showProRibbon = showProRibbon,
            languageCode = languageCode,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 2.dp, y = (-4).dp)
        )
    }
}

@Composable
private fun PackCardForeground(
    pack: StickerPack,
    showProRibbon: Boolean,
    languageCode: String
) {
    val colors = Palette.current
    val previewItems = remember(pack.items) { pack.items.take(3) }

    Column(
        verticalArrangement = Arrangement.SpaceBetween,
        modifier = Modifier.fillMaxSize()
    ) {
        FannedPreviewStickers(
            items = previewItems,
            fallbackCoverUrl = pack.coverImageUrl,
            shiftLeft = showProRibbon,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 16.dp)
                .height(70.dp)
        )

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 36.dp)
                .padding(start = 18.dp, end = 18.dp, bottom = 10.dp)
        ) {
            Text(
                text = pack.title(languageCode),
                style = PeelTypography.handwritten(14.5f).copy(lineHeight = 17.5.sp),
                color = colors.staticPaperInk,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}

@Composable
private fun FannedPreviewStickers(
    items: List<StickerItem>,
    fallbackCoverUrl: String?,
    shiftLeft: Boolean,
    modifier: Modifier = Modifier
) {
    val count = items.size
    val stickerSize = if (count <= 1) 58.dp else 48.dp
    val shiftDp = if (shiftLeft) (-10).dp else 0.dp

    Box(contentAlignment = Alignment.Center, modifier = modifier) {
        if (items.isEmpty() && !fallbackCoverUrl.isNullOrBlank()) {
            StickerArtwork(
                assetKey = "",
                remoteUrl = fallbackCoverUrl,
                size = stickerSize,
                modifier = Modifier.offset(x = shiftDp)
            )
        }
        items.forEachIndexed { index, item ->
            val spread = when (count) {
                1 -> 0f
                2 -> if (index == 0) -20f else 20f
                else -> (index - 1) * 21f
            }
            val tilt = when (count) {
                1 -> -3f
                2 -> if (index == 0) -8f else 7f
                else -> (index - 1) * 9f
            }
            val liftY = if (count == 3 && index == 1) (-4).dp else 2.dp

            StickerArtwork(
                assetKey = item.itemKey,
                remoteUrl = item.resolvedRemoteUrl ?: fallbackCoverUrl,
                size = stickerSize,
                modifier = Modifier
                    .offset(x = spread.dp + shiftDp, y = liftY)
                    .graphicsLayer { rotationZ = tilt }
            )
        }
    }
}

@Composable
private fun PackCardPriceOverlay(
    pack: StickerPack,
    owned: Boolean,
    showProRibbon: Boolean,
    languageCode: String,
    modifier: Modifier = Modifier
) {
    val proBottomLabel = when {
        pack.isProExclusive -> L10n.text("shopv2.proOnlyShort", languageCode)
        pack.proPriceFish == 0 -> L10n.text("shop.free", languageCode).lowercase()
        else -> pack.proPriceFish.toString()
    }

    Column(
        horizontalAlignment = Alignment.End,
        modifier = modifier
    ) {
        if (owned) {
            PackOwnedBadge(label = L10n.text("shop.owned", languageCode))
        } else {
            if (!pack.isProExclusive) {
                val priceLabel = if (pack.regularPriceFish == 0) {
                    L10n.text("shop.free", languageCode)
                } else {
                    pack.regularPriceFish.toString()
                }
                CornerPriceTagBadge(text = priceLabel)
            }
            if (showProRibbon) {
                ProRibbonBookmark(
                    topText = "Pro",
                    bottomText = proBottomLabel,
                    modifier = Modifier.padding(end = 4.dp)
                )
            }
        }
    }
}

@Composable
internal fun PackOwnedBadge(
    label: String,
    modifier: Modifier = Modifier
) {
    val creamText = Color(0xFFFCF7ED)
    val sageBg = Color(0xFF4F6A51)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(3.dp),
        modifier = modifier
            .shadow(2.dp, CircleShape)
            .clip(CircleShape)
            .background(sageBg)
            .border(BorderStroke(1.dp, creamText.copy(alpha = 0.6f)), CircleShape)
            .padding(horizontal = 8.dp, vertical = 4.dp)
    ) {
        Icon(
            imageVector = Icons.Default.Check,
            contentDescription = null,
            tint = creamText,
            modifier = Modifier.size(10.dp)
        )
        Text(
            text = label,
            style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.Bold),
            color = creamText,
            maxLines = 1
        )
    }
}

@Composable
internal fun CornerPriceTagBadge(
    text: String,
    modifier: Modifier = Modifier
) {
    val shape = remember { LeftPointingTagShape() }
    val darkKraftInk = Color(0xFF2B241E)
    val walnutRim = Color(0xFF6B4D30)
    val tagGradient = Brush.verticalGradient(
        colors = listOf(Color(0xFFFDF0C2), Color(0xFFF2D9A0))
    )

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        modifier = modifier
            .shadow(3.dp, shape)
            .clip(shape)
            .background(tagGradient)
            .border(BorderStroke(1.2.dp, walnutRim.copy(alpha = 0.85f)), shape)
            .padding(start = 11.dp, end = 8.dp, top = 4.dp, bottom = 4.dp)
    ) {
        Box(
            modifier = Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(walnutRim.copy(alpha = 0.20f))
                .border(BorderStroke(1.2.dp, walnutRim), CircleShape)
        )
        Text(
            text = text,
            style = PeelTypography.fishDigits.copy(fontWeight = FontWeight.Bold),
            color = darkKraftInk,
            maxLines = 1
        )
    }
}

@Composable
internal fun ProRibbonBookmark(
    topText: String,
    bottomText: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val shape = remember { RibbonTailShape() }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = modifier
            .defaultMinSize(minWidth = 36.dp)
            .shadow(2.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(shape)
            .background(colors.lavenderSoft)
            .border(BorderStroke(1.1.dp, colors.lavender), shape)
            .padding(start = 6.dp, end = 6.dp, top = 5.dp, bottom = 10.dp)
    ) {
        Text(
            text = topText,
            style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1
        )
        Text(
            text = bottomText,
            style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PackDetailSheet(
    pack: StickerPack,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    onTrySticker: (String) -> Unit,
    onPurchased: (StickerPack) -> Unit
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
                title = pack.title(lang),
                closeLabel = L10n.text("common.close", lang),
                onClose = onDismiss
            )

            PackDetailSheetBody(
                pack = pack,
                appStore = appStore,
                appState = appState,
                callbacks = callbacks,
                onDismiss = onDismiss,
                onTrySticker = onTrySticker,
                onPurchased = onPurchased
            )
        }
    }
}

@Composable
private fun PackDetailSheetBody(
    pack: StickerPack,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    onTrySticker: (String) -> Unit,
    onPurchased: (StickerPack) -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    var working by remember { mutableStateOf(false) }
    val quote = remember(pack, appState.isPro, appState.fishBalance, appState.ownedPackIds) {
        appStore.quotePack(pack)
    }
    val detailText = pack.detail(lang)
    val firstStickerKey = pack.items.firstOrNull()?.itemKey

    Column(
        verticalArrangement = Arrangement.spacedBy(16.dp),
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp)
    ) {
        if (detailText.isNotBlank()) {
            Text(
                text = detailText,
                style = PeelTypography.body(),
                color = colors.inkSecondary
            )
        }

        val authorLabel = pack.resolvedAuthorName
        if (!authorLabel.isNullOrBlank()) {
            Text(
                text = "© $authorLabel",
                style = PeelTypography.caption(weight = FontWeight.SemiBold),
                color = colors.inkTertiary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        DualPriceComparisonRow(
            regularPriceFish = pack.regularPriceFish,
            proPriceFish = pack.proPriceFish,
            isProExclusive = pack.isProExclusive,
            isUserPro = appState.isPro,
            languageCode = lang,
            onOpenPaywall = callbacks.onOpenPaywall
        )

        PackStickersPreviewGrid(items = pack.items)

        PackPurchaseActionSection(
            quoteStatus = quote.status,
            quoteBlock = quote.block,
            finalPrice = quote.finalPrice,
            fishBalance = appState.fishBalance,
            working = working,
            languageCode = lang,
            onOpenPaywall = callbacks.onOpenPaywall,
            onShowInsufficientFish = {
                PeelHaptics.soft(context)
                val shortfall = max(1, quote.finalPrice - appState.fishBalance)
                onDismiss()
                callbacks.onRequestShortfallSheet(shortfall)
            },
            onConfirmPurchase = {
                if (!working) {
                    working = true
                    scope.launch {
                        val ok = appStore.purchaseStickerPack(pack)
                        working = false
                        if (ok) {
                            PeelHaptics.solid(context)
                            onPurchased(pack)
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
            }
        )

        if (!firstStickerKey.isNullOrBlank()) {
            StitchedPillButton(
                text = L10n.text("shop.try", lang),
                onClick = { onTrySticker(firstStickerKey) },
                role = StitchedPillRole.CREAM,
                fullWidth = true
            )
        }

        Spacer(modifier = Modifier.height(12.dp))
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun DualPriceComparisonRow(
    regularPriceFish: Int,
    proPriceFish: Int,
    isProExclusive: Boolean,
    isUserPro: Boolean,
    languageCode: String,
    onOpenPaywall: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        if (!isProExclusive) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.butterSoft)
                    .padding(horizontal = 10.dp, vertical = 7.dp)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 16.dp)
                Text(
                    text = L10n.format("shop.regularAmount", languageCode, regularPriceFish),
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1
                )
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier
                .defaultMinSize(minHeight = 36.dp)
                .clip(CircleShape)
                .background(colors.lavenderSoft)
                .clickable(enabled = !isUserPro) {
                    PeelHaptics.selection(context)
                    onOpenPaywall()
                }
                .padding(horizontal = 10.dp, vertical = 7.dp)
        ) {
            StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 15.dp)
            Text(
                text = L10n.format("shop.memberAmount", languageCode, proPriceFish),
                style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun PackStickersPreviewGrid(items: List<StickerItem>) {
    val rows = remember(items) { items.chunked(3) }

    DeckledPaperCard(
        seed = 31,
        contentPadding = PaddingValues(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            rows.forEach { row ->
                PackStickersPreviewRow(row = row)
            }
        }
    }
}

@Composable
private fun PackStickersPreviewRow(row: List<StickerItem>) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        row.forEach { sticker ->
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.weight(1f)
            ) {
                StickerArtwork(
                    assetKey = sticker.itemKey,
                    remoteUrl = sticker.resolvedRemoteUrl,
                    size = 78.dp
                )
            }
        }
        repeat(3 - row.size) {
            Spacer(modifier = Modifier.weight(1f))
        }
    }
}

@Composable
private fun PackPurchaseActionSection(
    quoteStatus: String,
    quoteBlock: PurchaseBlock?,
    finalPrice: Int,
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
                    text = L10n.text("shop.owned", languageCode),
                    style = PeelTypography.cardTitle,
                    color = colors.waxSage
                )
            }
        }
        quoteBlock == PurchaseBlock.PRO_REQUIRED -> {
            StitchedPillButton(
                text = L10n.text("shop.exclusive", languageCode),
                onClick = onOpenPaywall,
                role = StitchedPillRole.PRIMARY,
                fullWidth = true
            )
        }
        else -> {
            val unaffordable = fishBalance < finalPrice || quoteBlock == PurchaseBlock.INSUFFICIENT_FISH
            val buttonLabel = if (finalPrice == 0) {
                L10n.text("shop.free", languageCode)
            } else {
                L10n.format("shop.buy", languageCode, finalPrice)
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

@Composable
internal fun StickerPackUnboxingDialog(
    pack: StickerPack,
    languageCode: String,
    quietMode: Boolean,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val flightController = LocalFlightController.current
    val scope = rememberCoroutineScope()

    var ripProgress by remember { mutableFloatStateOf(0f) }
    var lastRipTickStep by remember { mutableIntStateOf(0) }
    var isRipped by remember { mutableStateOf(false) }
    var stickersBursted by remember { mutableStateOf(false) }

    val animatedRip by animateFloatAsState(
        targetValue = ripProgress,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quietMode),
        label = "unboxRipProgress"
    )

    fun completeRip() {
        if (isRipped) return
        PeelHaptics.solid(context, 0.9f)
        SoundPlayer.play(EditorSFX.PAGE_PEEL)
        ripProgress = 1f
        isRipped = true
        stickersBursted = true
        scope.launch {
            delay(160L)
            SoundPlayer.play(EditorSFX.CHIME)
            PeelHaptics.celebrate(context)
        }
    }

    fun tuckAndClose() {
        PeelHaptics.soft(context)
        val hasTarget = flightController.anchorCenter(FlightAnchorID.DOCK_JOURNAL) != null
        if (hasTarget) {
            pack.items.take(3).forEachIndexed { idx, item ->
                flightController.launchSticker(
                    assetKey = item.itemKey,
                    fromAnchor = UNBOX_POUCH_ANCHOR,
                    toAnchor = FlightAnchorID.DOCK_JOURNAL,
                    sizeDp = 44.dp,
                    delayMs = idx * 75L
                )
            }
        } else {
            flightController.bouncingAnchors[FlightAnchorID.DOCK_JOURNAL] = System.currentTimeMillis()
        }
        onDismiss()
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(colors.canvas)
        ) {
            PaperGrainOverlay(opacity = 0.06f, seed = 0x554E4258L, modifier = Modifier.matchParentSize())

            UnboxingDialogContent(
                pack = pack,
                languageCode = languageCode,
                quietMode = quietMode,
                isRipped = isRipped,
                stickersBursted = stickersBursted,
                ripProgress = animatedRip,
                onDragDeltaProgress = { nextProgress ->
                    if (!isRipped) {
                        ripProgress = nextProgress
                        val step = (nextProgress * 6f).toInt()
                        if (step > lastRipTickStep) {
                            lastRipTickStep = step
                            PeelHaptics.ratchetTick(context)
                        }
                        if (nextProgress >= UNBOX_RIP_THRESHOLD) {
                            completeRip()
                        }
                    }
                },
                onDragReleasedIncomplete = {
                    if (!isRipped) {
                        ripProgress = 0f
                        lastRipTickStep = 0
                    }
                },
                onTapRipFallback = ::completeRip,
                onKeepAndClose = ::tuckAndClose
            )
        }
    }
}

@Composable
private fun UnboxingDialogContent(
    pack: StickerPack,
    languageCode: String,
    quietMode: Boolean,
    isRipped: Boolean,
    stickersBursted: Boolean,
    ripProgress: Float,
    onDragDeltaProgress: (Float) -> Unit,
    onDragReleasedIncomplete: () -> Unit,
    onTapRipFallback: () -> Unit,
    onKeepAndClose: () -> Unit
) {
    val colors = Palette.current
    val flightController = LocalFlightController.current
    val headerKey = if (isRipped) "shopv2.unbox.revealed" else "shopv2.unbox.title"

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.SpaceBetween,
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 24.dp, vertical = 24.dp)
    ) {
        Text(
            text = L10n.text(headerKey, languageCode),
            style = PeelTypography.pageTitle,
            color = colors.ink,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 12.dp)
        )

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .height(300.dp)
        ) {
            if (stickersBursted) {
                BurstedStickersFan(
                    items = pack.items.take(6),
                    quietMode = quietMode
                )
            }

            UnboxingKraftPouchStage(
                pack = pack,
                languageCode = languageCode,
                quietMode = quietMode,
                isRipped = isRipped,
                ripProgress = ripProgress,
                onDragDeltaProgress = onDragDeltaProgress,
                onDragReleasedIncomplete = onDragReleasedIncomplete,
                modifier = Modifier.flightAnchor(UNBOX_POUCH_ANCHOR, flightController)
            )
        }

        UnboxingBottomActions(
            isRipped = isRipped,
            languageCode = languageCode,
            onTapRipFallback = onTapRipFallback,
            onKeepAndClose = onKeepAndClose
        )
    }
}

@Composable
private fun UnboxingKraftPouchStage(
    pack: StickerPack,
    languageCode: String,
    quietMode: Boolean,
    isRipped: Boolean,
    ripProgress: Float,
    onDragDeltaProgress: (Float) -> Unit,
    onDragReleasedIncomplete: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val packetBitmap = remember(context) { AssetBitmapCache.load(context, "obj_sticker_packet") }
    val pouchOffsetY by animateFloatAsState(
        targetValue = if (isRipped) 56f else 16f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quietMode),
        label = "pouchDropY"
    )
    val pouchScale by animateFloatAsState(
        targetValue = if (isRipped) 0.92f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quietMode),
        label = "pouchScale"
    )
    val pouchAlpha by animateFloatAsState(
        targetValue = if (isRipped) 0.55f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quietMode),
        label = "pouchAlpha"
    )
    val pouchShape = RoundedCornerShape(14.dp)

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = modifier.size(width = 264.dp, height = 236.dp)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(width = 264.dp, height = 204.dp)
                .offset(y = pouchOffsetY.dp)
                .graphicsLayer {
                    scaleX = pouchScale
                    scaleY = pouchScale
                    alpha = pouchAlpha
                }
                .shadow(10.dp, pouchShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(pouchShape)
        ) {
            if (packetBitmap != null) {
                Image(
                    bitmap = packetBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Box(modifier = Modifier.fillMaxSize().background(colors.kraft))
            }

            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.padding(horizontal = 16.dp)
            ) {
                Text(
                    text = pack.title(languageCode),
                    style = PeelTypography.sectionTitle,
                    color = colors.staticPaperInk,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = L10n.format("shopv2.unbox.packCount", languageCode, pack.items.size),
                    style = PeelTypography.caption(weight = FontWeight.Medium),
                    color = colors.staticPaperInk.copy(alpha = 0.76f)
                )
            }
        }

        if (!isRipped) {
            PerforatedTearStrip(
                ripProgress = ripProgress,
                onDragDeltaProgress = onDragDeltaProgress,
                onDragReleasedIncomplete = onDragReleasedIncomplete,
                modifier = Modifier.offset(y = 4.dp)
            )
        }
    }
}

@Composable
private fun PerforatedTearStrip(
    ripProgress: Float,
    onDragDeltaProgress: (Float) -> Unit,
    onDragReleasedIncomplete: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val density = LocalDensity.current
    val stripWidthPx = with(density) { 264.dp.toPx() }
    val tearInk = Color(0xFF403024)
    val stripShape = RoundedCornerShape(9.dp)
    val crimpBrush = Brush.verticalGradient(
        colors = listOf(Color(0xFFF2E3C7), Color(0xFFE3CCA8))
    )

    Box(
        contentAlignment = Alignment.CenterStart,
        modifier = modifier
            .size(width = 264.dp, height = 38.dp)
            .offset(x = (ripProgress * 12f).dp, y = (-ripProgress * 16f).dp)
            .graphicsLayer {
                rotationZ = -ripProgress * 12f
                transformOrigin = TransformOrigin(1f, 0f)
            }
            .clip(stripShape)
            .background(crimpBrush)
            .border(BorderStroke(1.dp, tearInk.copy(alpha = 0.32f)), stripShape)
            .pointerInput(Unit) {
                var dragSumPx = 0f
                detectHorizontalDragGestures(
                    onDragStart = { dragSumPx = 0f },
                    onHorizontalDrag = { change, dragAmount ->
                        change.consume()
                        dragSumPx = (dragSumPx + dragAmount).coerceAtLeast(0f)
                        val progress = (dragSumPx / (stripWidthPx * 0.78f)).coerceIn(0f, 1f)
                        onDragDeltaProgress(progress)
                    },
                    onDragEnd = onDragReleasedIncomplete,
                    onDragCancel = onDragReleasedIncomplete
                )
            }
    ) {
        val linerWidth = (264f * ripProgress).coerceAtLeast(48f).dp
        Box(
            modifier = Modifier
                .width(linerWidth)
                .height(38.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(colors.sageSoft.copy(alpha = 0.78f))
        )

        Canvas(modifier = Modifier.fillMaxSize()) {
            drawLine(
                color = tearInk.copy(alpha = 0.45f),
                start = Offset(12.dp.toPx(), 34.dp.toPx()),
                end = Offset(size.width - 12.dp.toPx(), 34.dp.toPx()),
                strokeWidth = 1.25.dp.toPx(),
                cap = StrokeCap.Round,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))
            )
        }

        PullTabHandle(
            tearInk = tearInk,
            modifier = Modifier.offset(x = (6f + ripProgress * 200f).dp)
        )
    }
}

@Composable
private fun PullTabHandle(
    tearInk: Color,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        modifier = modifier
            .height(28.dp)
            .shadow(2.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(CircleShape)
            .background(Color(0xFFFCF5E6))
            .border(BorderStroke(1.dp, tearInk.copy(alpha = 0.38f)), CircleShape)
            .padding(horizontal = 10.dp)
    ) {
        Box(
            modifier = Modifier
                .size(4.dp)
                .clip(CircleShape)
                .background(tearInk.copy(alpha = 0.38f))
        )
        Icon(
            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = tearInk,
            modifier = Modifier.size(14.dp)
        )
        Icon(
            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = tearInk.copy(alpha = 0.65f),
            modifier = Modifier.size(14.dp)
        )
    }
}

@Composable
private fun BurstedStickersFan(
    items: List<StickerItem>,
    quietMode: Boolean
) {
    val count = items.size.coerceAtLeast(1)
    val burstScale by animateFloatAsState(
        targetValue = 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quietMode),
        label = "burstStickerScale"
    )

    Box(contentAlignment = Alignment.Center) {
        items.forEachIndexed { index, item ->
            val normalized = if (count == 1) 0f else (index.toFloat() / (count - 1)) - 0.5f
            val fanAngle = normalized * 34f
            val offsetX = normalized * min(count * 44f, 188f)
            val offsetY = -72f + abs(normalized) * 34f

            StickerArtwork(
                assetKey = item.itemKey,
                remoteUrl = item.resolvedRemoteUrl,
                size = 82.dp,
                modifier = Modifier
                    .offset(x = offsetX.dp, y = offsetY.dp)
                    .graphicsLayer {
                        rotationZ = fanAngle
                        scaleX = burstScale
                        scaleY = burstScale
                    }
            )
        }
    }
}

@Composable
private fun UnboxingBottomActions(
    isRipped: Boolean,
    languageCode: String,
    onTapRipFallback: () -> Unit,
    onKeepAndClose: () -> Unit
) {
    val colors = Palette.current
    if (isRipped) {
        StitchedPillButton(
            text = L10n.text("shopv2.unbox.keep", languageCode),
            onClick = onKeepAndClose,
            role = StitchedPillRole.PRIMARY,
            fullWidth = true
        )
    } else {
        val hintText = L10n.text("shopv2.unbox.hint", languageCode).trim()
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            if (hintText.isNotEmpty()) {
                Text(
                    text = hintText,
                    style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Center
                )
            }
            StitchedPillButton(
                text = L10n.text("shopv2.unbox.tapFallback", languageCode),
                onClick = onTapRipFallback,
                role = StitchedPillRole.CREAM,
                compact = true
            )
        }
    }
}
