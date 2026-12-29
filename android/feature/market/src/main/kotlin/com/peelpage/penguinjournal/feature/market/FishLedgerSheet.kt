package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.data.db.FishLedgerEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.EmptyStage
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.economy.RewardCalculator
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.abs

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FishLedgerSheet(
    appState: PeelAppState,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.paperCream
    ) {
        RuledLedgerPaperBackground(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(0.92f)
                .navigationBarsPadding()
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                MarketSheetTopBar(
                    title = L10n.text("ledger.title", lang),
                    closeLabel = L10n.text("common.close", lang),
                    onClose = onDismiss
                )

                FishLedgerContent(
                    appState = appState,
                    languageCode = lang
                )
            }
        }
    }
}

@Composable
private fun FishLedgerContent(
    appState: PeelAppState,
    languageCode: String
) {
    val rows = appState.ledger
    val totalEarned = remember(rows) {
        rows.filter { it.delta > 0 }.sumOf { it.delta }
    }
    val totalSpent = remember(rows) {
        rows.filter { it.delta < 0 }.sumOf { abs(it.delta) }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(18.dp),
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 14.dp)
    ) {
        LedgerBalanceSummaryCard(
            balance = appState.fishBalance,
            totalEarned = totalEarned,
            totalSpent = totalSpent,
            hasRows = rows.isNotEmpty(),
            languageCode = languageCode
        )

        if (rows.isEmpty()) {
            EmptyStage(
                stickerKey = UIStickerAsset.BADGE_FISH_COIN.key,
                title = L10n.text("ledger.title", languageCode),
                body = L10n.text("ledger.empty", languageCode),
                modifier = Modifier.padding(top = 12.dp)
            )
        } else {
            LedgerEntriesSection(
                rows = rows,
                languageCode = languageCode
            )
        }

        Spacer(modifier = Modifier.height(24.dp))
    }
}

@Composable
private fun LedgerBalanceSummaryCard(
    balance: Int,
    totalEarned: Int,
    totalSpent: Int,
    hasRows: Boolean,
    languageCode: String
) {
    val colors = Palette.current

    Box(modifier = Modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 55,
            contentPadding = PaddingValues(18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                LedgerBalanceHeroRow(
                    balance = balance,
                    languageCode = languageCode
                )

                if (hasRows) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        LedgerSummaryPill(
                            title = L10n.text("ledgerv2.earned", languageCode),
                            amount = if (totalEarned > 0) "+$totalEarned" else "0",
                            tint = colors.sageSoft,
                            accent = colors.waxSage,
                            modifier = Modifier.weight(1f)
                        )
                        LedgerSummaryPill(
                            title = L10n.text("ledgerv2.spent", languageCode),
                            amount = if (totalSpent > 0) "-$totalSpent" else "0",
                            tint = colors.butterSoft,
                            accent = colors.coral,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.BUTTER,
            width = 78.dp,
            height = 18.dp,
            rotationDegrees = -2f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun LedgerBalanceHeroRow(
    balance: Int,
    languageCode: String
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(60.dp)
                .clip(CircleShape)
                .background(colors.cottageGlow.copy(alpha = 0.6f))
        ) {
            StickerImageView(
                asset = UIStickerAsset.BADGE_FISH_COIN,
                size = 48.dp,
                modifier = Modifier.graphicsLayer { rotationZ = -5f }
            )
        }

        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = L10n.text("ledgerv2.balanceLabel", languageCode),
                style = PeelTypography.handwritten(18f),
                color = colors.inkSecondary
            )
            Text(
                text = balance.toString(),
                style = PeelTypography.fishDigits.copy(
                    fontSize = 32.sp,
                    fontWeight = FontWeight.Bold
                ),
                color = colors.ink
            )
        }
    }
}

@Composable
private fun LedgerSummaryPill(
    title: String,
    amount: String,
    tint: Color,
    accent: Color,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(12.dp)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
        modifier = modifier
            .clip(shape)
            .background(tint.copy(alpha = 0.75f))
            .drawBehind {
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.6f),
                    cornerRadius = CornerRadius(12.dp.toPx(), 12.dp.toPx()),
                    style = Stroke(
                        width = 0.9.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.5.dp.toPx(), 2.5.dp.toPx()))
                    )
                )
            }
            .padding(horizontal = 12.dp, vertical = 7.dp)
    ) {
        Text(
            text = title,
            style = PeelTypography.caption(),
            color = colors.inkSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Spacer(modifier = Modifier.width(4.dp))
        Text(
            text = amount,
            style = PeelTypography.fishDigits.copy(fontSize = 13.5.sp, fontWeight = FontWeight.Bold),
            color = accent,
            maxLines = 1
        )
    }
}

@Composable
private fun LedgerEntriesSection(
    rows: List<FishLedgerEntity>,
    languageCode: String
) {
    val colors = Palette.current
    val cardShape = RoundedCornerShape(18.dp)
    val dateFormatter = remember(languageCode) {
        DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
            .withLocale(L10n.localeFor(languageCode))
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(
            text = L10n.text("ledgerv2.entriesHeader", languageCode),
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            modifier = Modifier.padding(start = 18.dp)
        )

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .shadow(4.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(cardShape)
                .background(colors.paperCream.copy(alpha = 0.94f))
                .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)), cardShape)
                .drawBehind {
                    val ruleX = 50.dp.toPx()
                    drawLine(
                        color = colors.coral.copy(alpha = 0.28f),
                        start = Offset(ruleX, 8.dp.toPx()),
                        end = Offset(ruleX, size.height - 8.dp.toPx()),
                        strokeWidth = 1.dp.toPx()
                    )
                }
                .padding(vertical = 6.dp)
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                rows.forEachIndexed { index, row ->
                    LedgerTransactionRow(
                        row = row,
                        languageCode = languageCode,
                        dateFormatter = dateFormatter
                    )
                    if (index < rows.lastIndex) {
                        LedgerDashedDivider()
                    }
                }
            }
        }
    }
}

@Composable
private fun LedgerDashedDivider() {
    val colors = Palette.current
    Canvas(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp)
            .height(1.dp)
    ) {
        drawLine(
            color = colors.stitchLine.copy(alpha = 0.55f),
            start = Offset(0f, 0f),
            end = Offset(size.width, 0f),
            strokeWidth = 1.dp.toPx(),
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
        )
    }
}

@Composable
private fun LedgerTransactionRow(
    row: FishLedgerEntity,
    languageCode: String,
    dateFormatter: DateTimeFormatter
) {
    val colors = Palette.current
    val formattedDate = remember(row.createdAtEpochMillis, languageCode) {
        runCatching {
            Instant.ofEpochMilli(row.createdAtEpochMillis)
                .atZone(ZoneId.systemDefault())
                .format(dateFormatter)
        }.getOrDefault("")
    }
    val isSpend = row.delta < 0
    val signedDelta = if (row.delta > 0) "+${row.delta}" else row.delta.toString()
    val badgeBg = (if (isSpend) colors.butterSoft else colors.sageSoft).copy(alpha = 0.65f)
    val badgeFg = if (isSpend) colors.coral else colors.waxSage

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 11.dp)
    ) {
        StickerArtwork(
            assetKey = resolveLedgerIconKey(row),
            size = 30.dp
        )

        Column(
            verticalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = L10n.text(resolveLedgerReasonKey(row), languageCode),
                style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (formattedDate.isNotEmpty()) {
                Text(
                    text = formattedDate,
                    style = PeelTypography.caption(),
                    color = colors.inkTertiary,
                    maxLines = 1
                )
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier
                .clip(CircleShape)
                .background(badgeBg)
                .padding(horizontal = 9.dp, vertical = 4.dp)
        ) {
            Text(
                text = signedDelta,
                style = PeelTypography.fishDigits.copy(fontSize = 15.5.sp, fontWeight = FontWeight.Bold),
                color = badgeFg,
                maxLines = 1
            )
            StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 16.dp)
        }
    }
}

internal fun resolveLedgerIconKey(row: FishLedgerEntity): String {
    if (row.reasonType == "item_purchase") {
        if (row.refID == GachaEngine.PULL_ITEM_ID) return "stk_item_gacha_box"
        if (row.refID.startsWith("food_")) return "stk_ui_feed_bowl"
    }
    return when (row.reasonType) {
        RewardCalculator.JOURNAL_REASON -> UIStickerAsset.NAV_JOURNAL.key
        RewardCalculator.STREAK_REASON, "quest", "achievement" -> UIStickerAsset.BADGE_STREAK.key
        "shop_purchase", "item_purchase", "gift_sticker_pack" -> UIStickerAsset.SHOP_STOREFRONT.key
        "gacha_pull", "gacha_draw", "gacha_refund" -> "stk_item_gacha_box"
        "adventure_return", "adventure_reward" -> "stk_ui_world_map"
        "seasonal_event" -> "stk_ui_event_lantern"
        "feed_penguin" -> "stk_ui_feed_bowl"
        "penguin_energized_bonus",
        "penguin_level_gift",
        "penguin_level_gift_double" -> UIStickerAsset.NAV_PENGUIN_ROOM.key
        "mood_jar" -> "stk_mood_happy"
        "ad_fish_topup",
        "friend_greeting",
        "welcome_gift",
        "announcement_gift",
        "return_gift",
        "starter_pack" -> UIStickerAsset.BADGE_FISH_COIN.key
        else -> UIStickerAsset.BADGE_FISH_COIN.key
    }
}

internal fun resolveLedgerReasonKey(row: FishLedgerEntity): String {
    if (row.reasonType == "item_purchase") {
        if (row.refID == GachaEngine.PULL_ITEM_ID) return "progress.reason.gacha_pull"
        if (row.refID.startsWith("food_")) return "progress.reason.feed_penguin"
    }
    return when (row.reasonType) {
        RewardCalculator.JOURNAL_REASON -> "reason.journal"
        RewardCalculator.STREAK_REASON -> "reason.streak"
        RewardCalculator.WELCOME_REASON, "welcome_gift" -> "ledgerv2.reason.welcome_gift"
        "starter_pack" -> "ledgerv2.reason.starter_pack"
        "announcement_gift" -> "ledgerv2.reason.announcement_gift"
        "shop_purchase" -> "reason.shop"
        "item_purchase" -> "progress.reason.item_purchase"
        "gift_sticker_pack" -> "ledgerv2.reason.gift_sticker_pack"
        "quest" -> "progress.reason.quest"
        "achievement" -> "progress.reason.achievement"
        "gacha_pull" -> "progress.reason.gacha_pull"
        "gacha_draw" -> "ledgerv2.reason.gacha_draw"
        "gacha_refund" -> "progress.reason.gacha_refund"
        "friend_greeting" -> "progress.reason.friend_greeting"
        "adventure_return", "adventure_reward" -> "progress.reason.adventure_return"
        "seasonal_event" -> "ledgerv2.reason.seasonal_event"
        "mood_jar" -> "progress.reason.mood_jar"
        "return_gift" -> "progress.reason.return_gift"
        "feed_penguin" -> "progress.reason.feed_penguin"
        "penguin_energized_bonus" -> "ledgerv2.reason.penguin_energized"
        "penguin_level_gift", "penguin_level_gift_double" -> "ledgerv2.reason.penguin_level_gift"
        "ad_fish_topup" -> "ledgerv2.reason.ad_fish_topup"
        else -> "reason.admin"
    }
}
