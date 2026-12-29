package com.peelpage.penguinjournal.feature.penguin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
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
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryKind
import com.peelpage.penguinjournal.core.designsystem.component.CompactRewardChip
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleIcon
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleStyle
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
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.items.ItemPurchaseBlock
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFoodMetadata
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinGrowthStage
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLevelProgress
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinMood
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitMetadata
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdOutcome
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdPlacement
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max

@Composable
internal fun CottageInlineFeedDrawer(
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    adQuotaTick: Int,
    isFeeding: Boolean,
    isWatchingFreeTreatAd: Boolean,
    onClose: () -> Unit,
    onClaimFreeTreat: (anchorId: String) -> Unit,
    onFeedShopItem: (item: ShopItem, anchorId: String) -> Unit,
    onOpenPaywall: () -> Unit,
    onRequestShortfallSheet: (shortfall: Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val foods = remember(appState.shopItems, appState.ownedItemQuantities) {
        appState.shopItems
            .filter { item ->
                item.kind == ShopItemKind.FOOD &&
                    (item.isAvailable || (appState.ownedItemQuantities[item.id] ?: 0) > 0)
            }
            .sortedBy { it.sortOrder }
    }
    val remainingFreeTreats = remember(adQuotaTick, appState.profile.revenuecatAppUserId) {
        rewardedAdService.remainingToday(
            appState.profile.revenuecatAppUserId,
            RewardedAdPlacement.DAILY_FREE_TREAT
        )
    }
    val shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp)

    Box(modifier = modifier.fillMaxWidth()) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .shadow(12.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(shape)
                .background(colors.canvas)
                .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), shape)
                .padding(bottom = 10.dp)
        ) {
            PaperGrainOverlay(opacity = 0.045f, seed = 63L, modifier = Modifier.matchParentSize())
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                FeedDrawerHeaderBar(
                    penguinName = appState.penguinDisplayName,
                    tier = appState.fullnessTier,
                    lang = lang,
                    onClose = onClose
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 14.dp, vertical = 4.dp)
                ) {
                    val adReadinessVersion by rewardedAdService.adReadinessVersion.collectAsState()
                    val freeTreatReady = remember(adReadinessVersion, appState.isPro) {
                        rewardedAdService.isPlacementReady(
                            placement = RewardedAdPlacement.DAILY_FREE_TREAT,
                            isPro = appState.isPro
                        )
                    }
                    LaunchedEffect(freeTreatReady, appState.isPro) {
                        if (!freeTreatReady && !appState.isPro) {
                            rewardedAdService.preload(RewardedAdPlacement.DAILY_FREE_TREAT)
                        }
                    }
                    DailyFreeTreatCard(
                        isPro = appState.isPro,
                        remaining = remainingFreeTreats,
                        adReady = freeTreatReady,
                        progress = appState.levelProgress,
                        isFeeding = isFeeding,
                        isWatchingAd = isWatchingFreeTreatAd,
                        lang = lang,
                        onClaim = onClaimFreeTreat
                    )
                    for (item in foods) {
                        FeedSnackCard(
                            item = item,
                            appStore = appStore,
                            appState = appState,
                            isFeeding = isFeeding,
                            lang = lang,
                            onFeedShopItem = onFeedShopItem,
                            onOpenPaywall = onOpenPaywall,
                            onRequestShortfallSheet = onRequestShortfallSheet
                        )
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.BUTTER,
            width = 68.dp,
            height = 15.dp,
            rotationDegrees = -1.5f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-7).dp)
        )
    }
}

@Composable
private fun FeedDrawerHeaderBar(
    penguinName: String,
    tier: PenguinFullnessTier,
    lang: String,
    onClose: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val isEnergized = tier == PenguinFullnessTier.ENERGIZED
    val statusText = if (isEnergized) {
        L10n.text("penguin.tier.energizedActiveShort", lang)
    } else {
        L10n.text("penguin.tier.feedToEnergizeShort", lang)
    }
    val closeDesc = L10n.text("common.close", lang)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp, top = 10.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = L10n.format("cottage.feed.drawerTitle", lang, penguinName),
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .weight(1f, fill = false)
                    .clip(CircleShape)
                    .background((if (isEnergized) colors.butterSoft else colors.paperCream).copy(alpha = 0.92f))
                    .border(
                        width = 0.9.dp,
                        color = if (isEnergized) colors.fish.copy(alpha = 0.65f) else colors.stitchLine.copy(alpha = 0.55f),
                        shape = CircleShape
                    )
                    .padding(horizontal = 8.dp, vertical = 3.5.dp)
            ) {
                if (isEnergized) {
                    StationerySparkleIcon(style = StationerySparkleStyle.GOLD, size = 11.5.dp)
                }
                Text(
                    text = statusText,
                    style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.SemiBold),
                    color = if (isEnergized) colors.ink else colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
                .semantics {
                    role = Role.Button
                    contentDescription = closeDesc
                }
                .clickable {
                    PeelHaptics.soft(context)
                    onClose()
                }
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(30.dp)
                    .clip(CircleShape)
                    .background(colors.paperCream)
                    .border(1.dp, colors.stitchLine.copy(alpha = 0.7f), CircleShape)
            ) {
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(15.dp)
                )
            }
        }
    }
}

@Composable
private fun DailyFreeTreatCard(
    isPro: Boolean,
    remaining: Int,
    adReady: Boolean,
    progress: PenguinLevelProgress,
    isFeeding: Boolean,
    isWatchingAd: Boolean,
    lang: String,
    onClaim: (anchorId: String) -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val flight = LocalFlightController.current
    val anchorId = "cottage.feed.freeTreat"
    val limit = RewardedAdPlacement.DAILY_FREE_TREAT.dailyLimit ?: 1
    val xpGain = RewardedAdPlacement.freeTreatAffectionGain(isPro)
    val canClaim = remaining > 0 && adReady && !isFeeding && !isWatchingAd
    val willLevel = remaining > 0 && adReady && progress.willLevelUp(xpGain)
    val shape = RoundedCornerShape(17.dp)

    val buttonText = when {
        remaining <= 0 -> L10n.text("penguin.feed.dailyDone", lang)
        !adReady -> L10n.text("ad.unavailableShort", lang)
        isWatchingAd -> L10n.text("ad.watchingShort", lang)
        isPro -> L10n.text("ad.proFreeFeedShort", lang)
        else -> L10n.text("ad.watchFreeFeedShort", lang)
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp),
        modifier = Modifier
            .width(124.dp)
            .shadow(3.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(shape)
            .background(colors.paperCream)
            .background(colors.butterSoft.copy(alpha = 0.32f))
            .border(1.1.dp, colors.fish.copy(alpha = 0.65f), shape)
            .padding(horizontal = 8.dp, vertical = 9.dp)
    ) {
        Box(
            contentAlignment = Alignment.CenterStart,
            modifier = Modifier
                .fillMaxWidth()
                .height(18.dp)
        ) {
            if (willLevel) {
                DirectLevelUpTag(targetLevel = progress.level + 1, lang = lang)
            } else {
                val quotaText = if (isPro) {
                    L10n.format("ad.proDailyQuota", lang, remaining, limit)
                } else {
                    L10n.format("ad.freeDailyQuota", lang, remaining, limit)
                }
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.butterSoft)
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = quotaText,
                        style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.Bold),
                        color = colors.ink,
                        maxLines = 1
                    )
                }
            }
        }

        HeartyTreatStickerIcon(
            modifier = Modifier
                .size(44.dp)
                .flightAnchor(anchorId, flight)
        )

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 34.dp)
        ) {
            Text(
                text = L10n.text("penguin.feed.dailyTreatTitle", lang),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
                color = colors.ink,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }

        val gainLabel = "+${RewardedAdPlacement.FREE_TREAT_HUNGER_GAIN} " +
            "${L10n.text("penguin.hunger.short", lang)} · +$xpGain XP"
        Text(
            text = gainLabel,
            style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )

        FreeTreatActionPill(
            isPro = isPro,
            remaining = if (adReady) remaining else 0,
            canClaim = canClaim,
            isWatchingAd = isWatchingAd,
            buttonText = buttonText,
            onClick = {
                PeelHaptics.soft(context, 0.7f)
                onClaim(anchorId)
            }
        )
    }
}

@Composable
private fun FreeTreatActionPill(
    isPro: Boolean,
    remaining: Int,
    canClaim: Boolean,
    isWatchingAd: Boolean,
    buttonText: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val pillBg = if (remaining > 0) Color(0xFF4F6A51) else colors.ink.copy(alpha = 0.08f)
    val pillFg = if (remaining > 0) Color(0xFFFCF7ED) else colors.inkSecondary

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 31.dp)
            .clip(CircleShape)
            .background(pillBg)
            .then(if (canClaim) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 6.dp, vertical = 4.dp)
    ) {
        if (isWatchingAd) {
            CircularProgressIndicator(
                color = pillFg,
                strokeWidth = 1.8.dp,
                modifier = Modifier.size(12.dp)
            )
            Spacer(modifier = Modifier.width(4.dp))
        } else if (remaining > 0) {
            if (isPro) {
                StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 13.dp)
            } else {
                Icon(
                    imageVector = Icons.Default.Favorite,
                    contentDescription = null,
                    tint = pillFg,
                    modifier = Modifier.size(11.dp)
                )
            }
            Spacer(modifier = Modifier.width(3.5.dp))
        }
        Text(
            text = buttonText,
            style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.Bold),
            color = pillFg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun FeedSnackCard(
    item: ShopItem,
    appStore: PeelAppStore,
    appState: PeelAppState,
    isFeeding: Boolean,
    lang: String,
    onFeedShopItem: (item: ShopItem, anchorId: String) -> Unit,
    onOpenPaywall: () -> Unit,
    onRequestShortfallSheet: (shortfall: Int) -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val flight = LocalFlightController.current
    val owned = appState.ownedItemQuantities[item.id] ?: 0
    val quote = remember(item, appState.isPro, appState.fishBalance, owned) {
        appStore.quoteItem(item, 1)
    }
    val meta = remember(item.metadataJSON) { PenguinFoodMetadata.parse(item.metadataJSON) }
    val willLevel = appState.levelProgress.willLevelUp(meta.affectionGain)
    val anchorId = "cottage.feed.${item.id}"
    val lacksFish = owned <= 0 &&
        (appState.fishBalance < quote.totalPrice || quote.block == ItemPurchaseBlock.INSUFFICIENT_FISH)
    val shape = RoundedCornerShape(17.dp)

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp),
        modifier = Modifier
            .width(124.dp)
            .shadow(3.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(shape)
            .background(colors.paperCream)
            .border(
                width = if (willLevel) 1.3.dp else 1.dp,
                color = if (willLevel) colors.lavender.copy(alpha = 0.85f) else colors.stitchLine.copy(alpha = 0.6f),
                shape = shape
            )
            .padding(horizontal = 8.dp, vertical = 9.dp)
    ) {
        Box(
            contentAlignment = Alignment.CenterStart,
            modifier = Modifier
                .fillMaxWidth()
                .height(18.dp)
        ) {
            if (willLevel) {
                DirectLevelUpTag(targetLevel = appState.levelProgress.level + 1, lang = lang)
            } else if (owned > 0) {
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.sageSoft)
                        .padding(horizontal = 6.5.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = "×$owned",
                        style = PeelTypography.caption(sizeSp = 10.5f, weight = FontWeight.Bold),
                        color = colors.waxSage,
                        maxLines = 1
                    )
                }
            }
        }

        StickerArtwork(
            assetKey = item.assetKey,
            size = 44.dp,
            modifier = Modifier.flightAnchor(anchorId, flight)
        )

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 34.dp)
        ) {
            Text(
                text = item.title(lang),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
                color = colors.ink,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }

        Text(
            text = "+${meta.hungerGain} ${L10n.text("penguin.hunger.short", lang)} · +${meta.affectionGain} XP",
            style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )

        SnackActionPill(
            owned = owned,
            totalPrice = quote.totalPrice,
            lacksFish = lacksFish,
            isFeeding = isFeeding,
            lang = lang,
            onClick = {
                if (isFeeding) return@SnackActionPill
                if (owned <= 0 && quote.block == ItemPurchaseBlock.PRO_REQUIRED) {
                    PeelHaptics.soft(context)
                    onOpenPaywall()
                } else if (owned <= 0 && lacksFish) {
                    PeelHaptics.soft(context)
                    onRequestShortfallSheet(max(1, quote.totalPrice - appState.fishBalance))
                } else {
                    onFeedShopItem(item, anchorId)
                }
            }
        )
    }
}

@Composable
private fun SnackActionPill(
    owned: Int,
    totalPrice: Int,
    lacksFish: Boolean,
    isFeeding: Boolean,
    lang: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val pillBg = when {
        owned > 0 -> colors.coral
        lacksFish -> colors.coral.copy(alpha = 0.14f)
        else -> colors.butterSoft.copy(alpha = 0.88f)
    }
    val pillBorder = when {
        owned > 0 -> Color.Transparent
        lacksFish -> colors.coral.copy(alpha = 0.55f)
        else -> colors.stitchLine.copy(alpha = 0.6f)
    }
    val pillFg = when {
        lacksFish -> colors.coral
        owned > 0 -> colors.stickerWhite
        else -> colors.ink
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 31.dp)
            .clip(CircleShape)
            .background(pillBg)
            .border(0.9.dp, pillBorder, CircleShape)
            .then(if (!isFeeding) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 8.dp, vertical = 4.dp)
    ) {
        if (owned > 0) {
            Text(
                text = L10n.text("penguin.feed.open", lang),
                style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                color = pillFg,
                maxLines = 1
            )
        } else {
            StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 13.5.dp)
            Spacer(modifier = Modifier.width(3.5.dp))
            Text(
                text = totalPrice.toString(),
                style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.Bold),
                color = pillFg,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun DirectLevelUpTag(targetLevel: Int, lang: String) {
    val colors = Palette.current
    Box(
        modifier = Modifier
            .clip(CircleShape)
            .background(colors.lavenderSoft)
            .border(0.8.dp, colors.lavender.copy(alpha = 0.65f), CircleShape)
            .padding(horizontal = 6.5.dp, vertical = 2.dp)
    ) {
        Text(
            text = L10n.format("penguin.feed.directLevelUpTag", lang, targetLevel),
            style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1
        )
    }
}

@Composable
private fun HeartyTreatStickerIcon(modifier: Modifier = Modifier) {
    val colors = Palette.current
    Box(contentAlignment = Alignment.Center, modifier = modifier) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val r = size.minDimension * 0.5f
            drawCircle(color = Color(0xFFFCF5E6), radius = r)
            val innerR = max(1f, r - 2.2.dp.toPx())
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFFCE8BD), Color(0xFFF2CC94)),
                    start = Offset.Zero,
                    end = Offset(size.width, size.height)
                ),
                radius = innerR
            )
            drawCircle(
                color = Color(0xAD855733),
                radius = innerR,
                style = Stroke(
                    width = 1.15.dp.toPx(),
                    cap = StrokeCap.Round,
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.2.dp.toPx(), 2.4.dp.toPx()))
                )
            )
        }
        StickerArtwork(
            assetKey = "stk_deco_coral_heart",
            size = 27.dp,
            modifier = Modifier
                .offset(x = (-1).dp, y = 1.dp)
                .graphicsLayer { rotationZ = -6f }
        )
        StickerArtwork(
            assetKey = "stk_deco_gold_star",
            size = 16.dp,
            modifier = Modifier
                .offset(x = 11.dp, y = (-11).dp)
                .graphicsLayer { rotationZ = 12f }
        )
    }
}

@Composable
internal fun PenguinCottageProfileSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    hasActiveFestival: Boolean,
    callbacks: PeelRootCallbacks,
    onOpenFeed: () -> Unit,
    onOpenWardrobe: () -> Unit,
    onOpenEvent: () -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()
    var showRenameModal by remember { mutableStateOf(false) }

    PenguinModalSheet(
        title = L10n.text("cottage.profile.title", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 14.dp)
        ) {
            ProfileCompanionSummaryCard(
                appState = appState,
                lang = lang,
                onTapRename = {
                    PeelHaptics.selection(context)
                    showRenameModal = true
                }
            )

            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(colors.paperCream)
                    .border(1.dp, colors.stitchLine.copy(alpha = 0.6f), RoundedCornerShape(18.dp))
                    .padding(horizontal = 16.dp, vertical = 10.dp)
            ) {
                Text(
                    text = L10n.text("cottage.profile.quietMode", lang),
                    style = PeelTypography.cardTitle,
                    color = colors.ink,
                    modifier = Modifier.weight(1f)
                )
                Switch(
                    checked = appState.penguinState.quietMode,
                    onCheckedChange = { enabled ->
                        SoundPlayer.isQuietMode = enabled
                        PeelHaptics.isQuietMode = enabled
                        scope.launch { appStore.setQuietMode(enabled) }
                    },
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = colors.stickerWhite,
                        checkedTrackColor = colors.waxSage
                    )
                )
            }

            ProfileQuickShortcuts(
                hasActiveFestival = hasActiveFestival,
                lang = lang,
                onOpenMarket = {
                    onDismiss()
                    callbacks.onOpenShop(null)
                },
                onOpenEvent = {
                    onDismiss()
                    onOpenEvent()
                },
                onOpenFeed = {
                    onDismiss()
                    onOpenFeed()
                },
                onOpenWardrobe = {
                    onDismiss()
                    onOpenWardrobe()
                },
                onShareOutfit = {
                    PeelHaptics.soft(context)
                    onDismiss()
                    callbacks.onOpenShareCard(ShareCardKind.WEEK_OUTFIT, null, null)
                }
            )
        }
    }

    if (showRenameModal) {
        PenguinRenameSheet(
            appStore = appStore,
            appState = appState,
            onDismiss = { showRenameModal = false }
        )
    }
}

@Composable
private fun ProfileCompanionSummaryCard(
    appState: PeelAppState,
    lang: String,
    onTapRename: () -> Unit
) {
    val colors = Palette.current
    val progress = appState.levelProgress
    val hunger = appState.effectiveHunger
    val tier = appState.fullnessTier
    val mood = PenguinCare.effectiveMood(appState.penguinState)
    val renameDesc = L10n.text("penguin.rename.title", lang)

    Box(modifier = Modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 19,
            containerColor = colors.paperCream,
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                ProfileIdentityRow(
                    appState = appState,
                    mood = mood,
                    progress = progress,
                    tier = tier,
                    renameDesc = renameDesc,
                    lang = lang,
                    onTapRename = onTapRename
                )
                ProfileProgressSection(progress = progress, hunger = hunger, tier = tier, lang = lang)
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 72.dp,
            height = 20.dp,
            rotationDegrees = 28f,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 10.dp, y = (-6).dp)
        )
    }
}

@Composable
private fun ProfileIdentityRow(
    appState: PeelAppState,
    mood: PenguinMood,
    progress: PenguinLevelProgress,
    tier: PenguinFullnessTier,
    renameDesc: String,
    lang: String,
    onTapRename: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        InteractivePenguinView(
            penguinState = appState.penguinState,
            baseState = PenguinAnimState.fromMood(mood),
            size = 92.dp,
            showGroundShadow = true
        )
        Column(
            verticalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier.weight(1f)
        ) {
            ProfileNameWithEditButton(
                name = appState.penguinDisplayName,
                renameDesc = renameDesc,
                onTapRename = onTapRename
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                val lvlStage = "${L10n.format("penguin.level", lang, progress.level)} · " +
                    L10n.text(progress.stage.titleKey, lang)
                Text(
                    text = lvlStage,
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    maxLines = 1
                )
                PenguinTierPillBadge(tier = tier, compact = true)
            }
        }
    }
}

@Composable
private fun ProfileNameWithEditButton(
    name: String,
    renameDesc: String,
    onTapRename: () -> Unit
) {
    val colors = Palette.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            text = name,
            style = PeelTypography.pageTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false)
        )
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
                .semantics {
                    role = Role.Button
                    contentDescription = renameDesc
                }
                .clickable(onClick = onTapRename)
        ) {
            Icon(
                imageVector = Icons.Default.Edit,
                contentDescription = null,
                tint = colors.inkSecondary,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
private fun ProfileProgressSection(
    progress: PenguinLevelProgress,
    hunger: Int,
    tier: PenguinFullnessTier,
    lang: String
) {
    val colors = Palette.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(modifier = Modifier.fillMaxWidth()) {
            Text(
                text = L10n.text("penguin.hunger.label", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.ink
            )
            Spacer(modifier = Modifier.weight(1f))
            Text(
                text = "$hunger/100",
                style = PeelTypography.caption(sizeSp = 13f, weight = FontWeight.Medium),
                color = colors.inkSecondary
            )
        }
        MiniStationeryProgressBar(
            fraction = hunger.toDouble() / 100.0,
            tint = PenguinFullnessTierStyle.barTint(tier, colors),
            useEnergizedGradient = tier == PenguinFullnessTier.ENERGIZED,
            height = 7.5.dp
        )

        Row(modifier = Modifier.fillMaxWidth()) {
            Text(
                text = L10n.text("penguin.affection.label", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.ink
            )
            Spacer(modifier = Modifier.weight(1f))
            val bondRight = when {
                progress.level >= PenguinLeveling.MAX_LEVEL -> L10n.text("penguin.level.max", lang)
                progress.isCloseToLevelUp ->
                    L10n.format("penguin.bond.nearNextShort", lang, progress.remainingXP, progress.level + 1)
                else -> "${progress.currentInLevel}/${progress.neededForNext} XP"
            }
            Text(
                text = bondRight,
                style = PeelTypography.caption(
                    sizeSp = 12.5f,
                    weight = if (progress.isCloseToLevelUp) FontWeight.Bold else FontWeight.Medium
                ),
                color = if (progress.isCloseToLevelUp) colors.lavender else colors.inkSecondary
            )
        }
        MiniStationeryProgressBar(
            fraction = progress.fraction,
            tint = colors.lavender,
            height = 7.5.dp
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 2.dp)
        ) {
            val isEnergized = tier == PenguinFullnessTier.ENERGIZED
            val buffText = if (isEnergized) {
                L10n.text("penguin.tier.energizedBuffShort", lang)
            } else {
                L10n.text("penguin.tier.feedToEnergizeShort", lang)
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.weight(1f)
            ) {
                if (isEnergized) {
                    StationerySparkleIcon(style = StationerySparkleStyle.GOLD, size = 12.dp)
                }
                Text(
                    text = buffText,
                    style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (progress.level < PenguinLeveling.MAX_LEVEL) {
                Spacer(modifier = Modifier.width(6.dp))
                Text(
                    text = L10n.format(
                        "penguin.bond.nextGiftShort",
                        lang,
                        progress.level + 1,
                        PenguinCare.LEVEL_UP_GIFT_BASE_FISH
                    ),
                    style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.SemiBold),
                    color = colors.waxSage,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun ProfileQuickShortcuts(
    hasActiveFestival: Boolean,
    lang: String,
    onOpenMarket: () -> Unit,
    onOpenEvent: () -> Unit,
    onOpenFeed: () -> Unit,
    onOpenWardrobe: () -> Unit,
    onShareOutfit: () -> Unit
) {
    val colors = Palette.current
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
            StitchedPillButton(
                text = L10n.text("shopv2.stallTitle", lang),
                onClick = onOpenMarket,
                role = StitchedPillRole.WARM,
                compact = true,
                fullWidth = true,
                modifier = Modifier.weight(1f)
            )
            if (hasActiveFestival) {
                StitchedPillButton(
                    text = L10n.text("world.cottage.event", lang),
                    onClick = onOpenEvent,
                    role = StitchedPillRole.SAGE,
                    compact = true,
                    fullWidth = true,
                    modifier = Modifier.weight(1f)
                )
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
            StitchedPillButton(
                text = L10n.text("cottage.charm.feed", lang),
                onClick = onOpenFeed,
                role = StitchedPillRole.PRIMARY,
                compact = true,
                fullWidth = true,
                modifier = Modifier.weight(1f)
            )
            StitchedPillButton(
                text = L10n.text("cottage.charm.dressUp", lang),
                onClick = onOpenWardrobe,
                role = StitchedPillRole.CREAM,
                compact = true,
                fullWidth = true,
                modifier = Modifier.weight(1f)
            )
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 44.dp)
                .shadow(3.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(CircleShape)
                .background(colors.woodWarm)
                .border(0.9.dp, colors.woodDark.copy(alpha = 0.55f), CircleShape)
                .clickable(onClick = onShareOutfit)
                .padding(horizontal = 16.dp, vertical = 10.dp)
        ) {
            Icon(
                imageVector = Icons.Default.Share,
                contentDescription = null,
                tint = colors.ink,
                modifier = Modifier.size(17.dp)
            )
            Spacer(modifier = Modifier.width(6.dp))
            Text(
                text = L10n.text("cottage.profile.shareOutfit", lang),
                style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1
            )
        }
    }
}

@Composable
internal fun PenguinRenameSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()
    var draft by remember(appState.penguinDisplayName) { mutableStateOf(appState.penguinDisplayName) }

    PenguinModalSheet(
        title = L10n.text("penguin.rename.title", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 14.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                InteractivePenguinView(
                    penguinState = appState.penguinState,
                    baseState = PenguinAnimState.WAVING,
                    size = 74.dp,
                    showGroundShadow = false
                )
                Text(
                    text = L10n.text("penguin.rename.prompt", lang),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it.take(24) },
                singleLine = true,
                placeholder = {
                    Text(
                        text = L10n.text("penguin.onboarding.namePlaceholder", lang),
                        style = PeelTypography.body(sizeSp = 16f),
                        color = colors.inkTertiary
                    )
                },
                textStyle = PeelTypography.cardTitle.copy(color = colors.ink),
                shape = RoundedCornerShape(14.dp),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedContainerColor = colors.paperCream,
                    unfocusedContainerColor = colors.paperCream,
                    focusedBorderColor = colors.lavender,
                    unfocusedBorderColor = colors.stitchLine.copy(alpha = 0.75f)
                ),
                modifier = Modifier.fillMaxWidth()
            )

            val trimmed = draft.trim()
            StitchedPillButton(
                text = L10n.text("penguin.rename.save", lang),
                enabled = trimmed.isNotEmpty(),
                fullWidth = true,
                role = StitchedPillRole.PRIMARY,
                onClick = {
                    if (trimmed.isNotEmpty()) {
                        PeelHaptics.celebrate(context)
                        scope.launch {
                            appStore.renamePenguin(trimmed)
                            onDismiss()
                        }
                    }
                }
            )
            Spacer(modifier = Modifier.height(8.dp))
        }
    }
}

@Composable
fun PenguinLevelUpGiftSheet(
    level: Int,
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    val claimedRef = remember(level) { AtomicBoolean(false) }
    var hasClaimed by remember(level) { mutableStateOf(false) }
    var isWatchingAd by remember(level) { mutableStateOf(false) }

    LaunchedEffect(level) {
        SoundPlayer.play(EditorSFX.FISH_CHIME)
    }

    DisposableEffect(level) {
        onDispose {
            if (claimedRef.compareAndSet(false, true)) {
                CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
                    appStore.claimLevelUpGift(level, doubled = false)
                }
            }
        }
    }

    val stageForLevel = PenguinLeveling.stage(level)
    val unlockedOutfitItem = remember(appState.shopItems, level) {
        appState.shopItems.firstOrNull { item ->
            item.kind == ShopItemKind.OUTFIT &&
                PenguinOutfitMetadata.parse(item.metadataJSON)?.unlockLevel == level
        }
    }
    val unlockedOutfitTitle = unlockedOutfitItem?.title(lang)
    val isStageMilestone = unlockedOutfitTitle.isNullOrBlank() && (level == 6 || level == 13)
    val milestoneText = when {
        !unlockedOutfitTitle.isNullOrBlank() -> L10n.format("penguin.levelUp.unlockedOutfit", lang, unlockedOutfitTitle)
        level == 6 || level == 13 -> L10n.text(stageForLevel.titleKey, lang)
        else -> L10n.format("penguin.levelUp.giftBadge", lang, PenguinCare.LEVEL_UP_GIFT_BASE_FISH)
    }

    val baseFish = PenguinCare.LEVEL_UP_GIFT_BASE_FISH
    val doubleFish = baseFish * 2
    val adReadinessVersion by rewardedAdService.adReadinessVersion.collectAsState()
    val adReady = remember(adReadinessVersion, appState.isPro) {
        rewardedAdService.isPlacementReady(
            placement = RewardedAdPlacement.LEVEL_UP_DOUBLE_GIFT,
            isPro = appState.isPro
        )
    }
    LaunchedEffect(adReady, appState.isPro) {
        if (!adReady && !appState.isPro) {
            rewardedAdService.preload(RewardedAdPlacement.LEVEL_UP_DOUBLE_GIFT)
        }
    }
    val doubleLabel = when {
        !adReady -> L10n.text("ad.unavailableShort", lang)
        isWatchingAd -> L10n.text("ad.watchingShort", lang)
        appState.isPro -> L10n.format("penguin.levelUp.proDouble", lang, doubleFish)
        else -> L10n.format("penguin.levelUp.watchDouble", lang, doubleFish)
    }

    fun handleClaimDouble() {
        if (hasClaimed || isWatchingAd || !adReady) return
        isWatchingAd = true
        scope.launch {
            val outcome = rewardedAdService.presentOrBypass(
                userId = appState.profile.revenuecatAppUserId,
                placement = RewardedAdPlacement.LEVEL_UP_DOUBLE_GIFT,
                isPro = appState.isPro
            )
            isWatchingAd = false
            if (outcome is RewardedAdOutcome.AdUnavailable) {
                callbacks.onShowToast(L10n.text("ad.unavailableShort", lang), null, null, null)
                return@launch
            }
            if (outcome is RewardedAdOutcome.Rewarded && claimedRef.compareAndSet(false, true)) {
                hasClaimed = true
                val granted = appStore.claimLevelUpGift(level, doubled = true)
                SoundPlayer.play(EditorSFX.FISH_CHIME)
                PeelHaptics.celebrate(context)
                if (granted > 0) {
                    callbacks.onShowToast(
                        L10n.format("fish.shortfall.claimedToast", lang, granted),
                        UIStickerAsset.BADGE_FISH_COIN.key,
                        null,
                        null
                    )
                }
                onDismiss()
            }
        }
    }

    fun handleClaimBase() {
        if (!claimedRef.compareAndSet(false, true)) return
        hasClaimed = true
        scope.launch {
            val granted = appStore.claimLevelUpGift(level, doubled = false)
            SoundPlayer.play(EditorSFX.FISH_CHIME)
            PeelHaptics.soft(context)
            if (granted > 0) {
                callbacks.onShowToast(
                    L10n.format("fish.shortfall.claimedToast", lang, granted),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            }
            onDismiss()
        }
    }

    PenguinModalSheet(
        title = null,
        onDismiss = {
            if (claimedRef.compareAndSet(false, true)) {
                hasClaimed = true
                CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
                    appStore.claimLevelUpGift(level, doubled = false)
                }
            }
            onDismiss()
        }
    ) {
        LevelUpGiftSheetBody(
            level = level,
            appState = appState,
            stageForLevel = stageForLevel,
            unlockedOutfitItem = unlockedOutfitItem,
            milestoneText = milestoneText,
            isStageMilestone = isStageMilestone,
            doubleLabel = doubleLabel,
            adReady = adReady,
            baseFish = baseFish,
            hasClaimed = hasClaimed,
            isWatchingAd = isWatchingAd,
            lang = lang,
            onClaimDouble = ::handleClaimDouble,
            onClaimBase = ::handleClaimBase
        )
    }
}

@Composable
private fun LevelUpGiftSheetBody(
    level: Int,
    appState: PeelAppState,
    stageForLevel: PenguinGrowthStage,
    unlockedOutfitItem: ShopItem?,
    milestoneText: String,
    isStageMilestone: Boolean,
    doubleLabel: String,
    adReady: Boolean,
    baseFish: Int,
    hasClaimed: Boolean,
    isWatchingAd: Boolean,
    lang: String,
    onClaimDouble: () -> Unit,
    onClaimBase: () -> Unit
) {
    val colors = Palette.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 20.dp, vertical = 14.dp)
    ) {
        DeckledPaperCard(
            seed = 73,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                InteractivePenguinView(
                    penguinState = appState.penguinState,
                    baseState = PenguinAnimState.HAPPY_BOUNCE,
                    stageOverride = stageForLevel,
                    size = 102.dp,
                    showGroundShadow = true
                )
                Text(
                    text = L10n.format("penguin.levelUp", lang, level),
                    style = PeelTypography.pageTitle,
                    color = colors.ink,
                    maxLines = 1
                )
                if (unlockedOutfitItem != null) {
                    CompactRewardChip(
                        assetKey = unlockedOutfitItem.assetKey,
                        kind = AssetCategoryKind.OUTFIT,
                        label = unlockedOutfitItem.title(lang),
                        languageCode = lang,
                        modifier = Modifier.semantics { contentDescription = milestoneText }
                    )
                } else {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(colors.lavenderSoft)
                            .border(BorderStroke(0.9.dp, colors.lavender.copy(alpha = 0.65f)), CircleShape)
                            .padding(horizontal = 12.dp, vertical = 5.dp)
                    ) {
                        if (isStageMilestone) {
                            StationerySparkleIcon(style = StationerySparkleStyle.LAVENDER, size = 13.dp)
                        }
                        Text(
                            text = milestoneText,
                            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
                            color = colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                StitchedPillButton(
                    text = doubleLabel,
                    role = if (adReady) StitchedPillRole.PRIMARY else StitchedPillRole.CREAM,
                    fullWidth = true,
                    enabled = adReady && !hasClaimed && !isWatchingAd,
                    leadingSticker = if (appState.isPro && !isWatchingAd) UIStickerAsset.BADGE_PRO_CROWN.key else null,
                    trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                    onClick = onClaimDouble
                )
                StitchedPillButton(
                    text = L10n.format("penguin.levelUp.claimBase", lang, baseFish),
                    role = StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    enabled = !hasClaimed && !isWatchingAd,
                    onClick = onClaimBase
                )
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.LAVENDER,
            width = 72.dp,
            height = 18.dp,
            rotationDegrees = -16f,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = 10.dp, y = (-6).dp)
        )
    }
}

@Composable
fun PenguinReturnLetterSheet(
    daysAway: Int,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    var claiming by remember { mutableStateOf(false) }

    fun handleClaimReturnGift() {
        if (claiming) return
        claiming = true
        scope.launch {
            val earned = appStore.claimReturnGift()
            SoundPlayer.play(EditorSFX.FISH_CHIME)
            PeelHaptics.celebrate(context)
            if (earned > 0) {
                callbacks.onShowToast(
                    L10n.format("penguin.return.claimed", lang, earned),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            }
            claiming = false
            onDismiss()
        }
    }

    PenguinModalSheet(
        title = null,
        closeText = L10n.text("common.close", lang),
        onDismiss = {
            CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
                appStore.dismissReturnLetter()
            }
            onDismiss()
        }
    ) {
        ReturnLetterSheetBody(
            daysAway = daysAway,
            appState = appState,
            claiming = claiming,
            lang = lang,
            onClaim = ::handleClaimReturnGift
        )
    }
}

@Composable
private fun ReturnLetterSheetBody(
    daysAway: Int,
    appState: PeelAppState,
    claiming: Boolean,
    lang: String,
    onClaim: () -> Unit
) {
    val colors = Palette.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 16.dp)
    ) {
        DeckledPaperCard(
            seed = 41,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(horizontal = 22.dp, vertical = 24.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                InteractivePenguinView(
                    penguinState = appState.penguinState,
                    baseState = PenguinAnimState.WAVING,
                    stageOverride = appState.levelProgress.stage,
                    size = 136.dp,
                    showGroundShadow = true
                )
                Text(
                    text = L10n.format("penguin.return.title", lang, appState.penguinDisplayName),
                    style = PeelTypography.pageTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center
                )
                Text(
                    text = L10n.format("penguin.return.body", lang, daysAway),
                    style = PeelTypography.body(sizeSp = 15.5f),
                    color = colors.inkSecondary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 4.dp)
                )
                StitchedPillButton(
                    text = L10n.text("penguin.return.claim", lang),
                    role = StitchedPillRole.PRIMARY,
                    fullWidth = true,
                    enabled = !claiming,
                    trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                    onClick = onClaim
                )
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 84.dp,
            height = 22.dp,
            rotationDegrees = 32f,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 12.dp, y = (-8).dp)
        )
    }
}
