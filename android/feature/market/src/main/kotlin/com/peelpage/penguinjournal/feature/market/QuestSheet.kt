package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBar
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBarStyle
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentItem
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.PeelFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.PeelFlightOverlay
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.progress.AchievementDefinition
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestDefinition
import com.peelpage.penguinjournal.core.domain.progress.DailyQuestKind
import com.peelpage.penguinjournal.core.domain.progress.QuestCatalog
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min

private enum class QuestSheetTab {
    DAILY,
    ACHIEVEMENTS
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QuestSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val sheetFlightController = remember { PeelFlightController() }
    var showInnerLedger by remember { mutableStateOf(false) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas
    ) {
        CompositionLocalProvider(LocalFlightController provides sheetFlightController) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .fillMaxHeight(0.92f)
                    .navigationBarsPadding()
            ) {
                PaperGrainOverlay(opacity = 0.055f, seed = 0x51555354L, modifier = Modifier.matchParentSize())

                Column(modifier = Modifier.fillMaxSize()) {
                    MarketSheetTopBar(
                        title = L10n.text("quest.title", lang),
                        closeLabel = L10n.text("common.close", lang),
                        onClose = onDismiss
                    )

                    QuestSheetBody(
                        appStore = appStore,
                        appState = appState,
                        callbacks = callbacks,
                        flightController = sheetFlightController,
                        onOpenLedger = { showInnerLedger = true }
                    )
                }

                PeelFlightOverlay(
                    controller = sheetFlightController,
                    modifier = Modifier.matchParentSize()
                )
            }
        }
    }

    if (showInnerLedger) {
        FishLedgerSheet(
            appState = appState,
            onDismiss = { showInnerLedger = false }
        )
    }
}

@Composable
private fun QuestSheetBody(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    flightController: PeelFlightController,
    onOpenLedger: () -> Unit
) {
    val context = LocalContext.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()

    var selectedTab by remember { mutableStateOf(QuestSheetTab.DAILY) }
    var busyId by remember { mutableStateOf<String?>(null) }

    val dailyQuests = remember(appState.dailyQuests) {
        appState.dailyQuests.ifEmpty {
            QuestCatalog.dailyQuests(DateKeys.day(System.currentTimeMillis()))
        }
    }
    val achievements = remember(appState.achievements) {
        appState.achievements.ifEmpty { QuestCatalog.achievements }
    }

    val completedTodayCount = dailyQuests.count { quest ->
        appState.claimedDailyQuestIdsToday.contains(quest.id) ||
            appStore.evaluateDailyQuestProgress(quest) >= quest.targetCount
    }

    val segmentItems = remember(lang) {
        listOf(
            WashiSegmentItem(
                value = QuestSheetTab.DAILY,
                title = L10n.text("progress.quests.dailyHeader", lang),
                tapeStyle = WashiTapeStyle.BUTTER
            ),
            WashiSegmentItem(
                value = QuestSheetTab.ACHIEVEMENTS,
                title = L10n.text("progress.quests.achievementsHeader", lang),
                tapeStyle = WashiTapeStyle.LAVENDER
            )
        )
    }

    fun handleClaimQuest(quest: DailyQuestDefinition, anchorId: String) {
        if (busyId != null) return
        busyId = quest.id
        scope.launch {
            val delta = appStore.claimDailyQuest(quest)
            busyId = null
            if (delta > 0) {
                PeelHaptics.celebrate(context)
                SoundPlayer.play(EditorSFX.FISH_CHIME)
                flightController.launchFish(
                    fromAnchor = anchorId,
                    toAnchor = FlightAnchorID.FISH_CHIP,
                    count = 3
                )
                callbacks.onShowToast(
                    L10n.format("fish.shortfall.claimedToast", lang, delta),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            } else {
                PeelHaptics.soft(context)
                callbacks.onShowToast(L10n.text("fish.none", lang), null, null, null)
            }
        }
    }

    fun handleClaimAchievement(ach: AchievementDefinition, anchorId: String) {
        if (busyId != null) return
        busyId = ach.id
        scope.launch {
            val delta = appStore.claimAchievement(ach)
            busyId = null
            if (delta > 0) {
                PeelHaptics.celebrate(context)
                SoundPlayer.play(EditorSFX.FISH_CHIME)
                flightController.launchFish(
                    fromAnchor = anchorId,
                    toAnchor = FlightAnchorID.FISH_CHIP,
                    count = 3
                )
                callbacks.onShowToast(
                    L10n.format("fish.shortfall.claimedToast", lang, delta),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            } else {
                PeelHaptics.soft(context)
                callbacks.onShowToast(L10n.text("fish.none", lang), null, null, null)
            }
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(16.dp),
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp)
    ) {
        QuestSummaryHeaderCard(
            completedCount = completedTodayCount,
            totalCount = dailyQuests.size,
            fishBalance = appState.fishBalance,
            languageCode = lang,
            onOpenLedger = onOpenLedger
        )

        WashiSegmentBar(
            selection = selectedTab,
            items = segmentItems,
            onSelect = { selectedTab = it },
            style = WashiSegmentBarStyle.WASHI_TAPE
        )

        if (selectedTab == QuestSheetTab.DAILY) {
            dailyQuests.forEachIndexed { index, quest ->
                val progress = appStore.evaluateDailyQuestProgress(quest)
                val completed = progress >= quest.targetCount
                val claimed = appState.claimedDailyQuestIdsToday.contains(quest.id)
                val anchorId = "quest_claim_${quest.id}"

                DailyQuestRowCard(
                    quest = quest,
                    index = index,
                    completed = completed,
                    claimed = claimed,
                    busy = busyId == quest.id,
                    anchorId = anchorId,
                    flightController = flightController,
                    languageCode = lang,
                    onClaim = { handleClaimQuest(quest, anchorId) }
                )
            }
        } else {
            achievements.forEachIndexed { index, ach ->
                val current = appStore.evaluateAchievementProgress(ach)
                val claimed = appState.claimedAchievementIds.contains(ach.id)
                val anchorId = "ach_claim_${ach.id}"

                AchievementRowCard(
                    achievement = ach,
                    index = index,
                    currentProgress = current,
                    claimed = claimed,
                    busy = busyId == ach.id,
                    anchorId = anchorId,
                    flightController = flightController,
                    languageCode = lang,
                    onClaim = { handleClaimAchievement(ach, anchorId) }
                )
            }
        }

        Spacer(modifier = Modifier.height(20.dp))
    }
}

@Composable
private fun QuestSummaryHeaderCard(
    completedCount: Int,
    totalCount: Int,
    fishBalance: Int,
    languageCode: String,
    onOpenLedger: () -> Unit
) {
    val colors = Palette.current

    DeckledPaperCard(
        seed = 7,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            StickerImageView(asset = UIStickerAsset.BADGE_STREAK, size = 34.dp)

            Column(
                verticalArrangement = Arrangement.spacedBy(2.dp),
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = L10n.text("progress.quests.dailyHeader", languageCode),
                    style = PeelTypography.cardTitle,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = L10n.format("questv2.summaryDone", languageCode, completedCount, totalCount),
                    style = PeelTypography.caption(),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            FishChip(
                amount = fishBalance,
                onClick = onOpenLedger
            )
        }
    }
}

@Composable
private fun DailyQuestRowCard(
    quest: DailyQuestDefinition,
    index: Int,
    completed: Boolean,
    claimed: Boolean,
    busy: Boolean,
    anchorId: String,
    flightController: PeelFlightController,
    languageCode: String,
    onClaim: () -> Unit
) {
    val colors = Palette.current
    val showClaimButton = completed && !claimed
    val tapeCycle = listOf(WashiTapeStyle.BUTTER, WashiTapeStyle.SAGE_GRID, WashiTapeStyle.CORAL)
    val cardBg = if (claimed) colors.sageSoft.copy(alpha = 0.65f) else colors.paperCream

    Box(modifier = Modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = index * 17 + 11,
            containerColor = cardBg,
            contentPadding = PaddingValues(top = 18.dp, start = 14.dp, end = 14.dp, bottom = 14.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StickerArtwork(
                    assetKey = resolveDailyQuestIcon(quest.kind),
                    size = 44.dp
                )

                DailyQuestTitleColumn(
                    quest = quest,
                    showClaimButton = showClaimButton,
                    languageCode = languageCode,
                    modifier = Modifier.weight(1f)
                )

                when {
                    claimed -> QuestStatusStamp(
                        text = L10n.text("progress.quests.claimed", languageCode),
                        active = true
                    )
                    showClaimButton -> StitchedPillButton(
                        text = L10n.format("progress.quests.claim", languageCode, quest.rewardFish),
                        onClick = onClaim,
                        role = StitchedPillRole.PRIMARY,
                        compact = true,
                        enabled = !busy,
                        trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                        modifier = Modifier.flightAnchor(anchorId, flightController)
                    )
                    else -> QuestStatusStamp(
                        text = L10n.text("progress.quests.locked", languageCode),
                        active = false
                    )
                }
            }
        }

        WashiTapeStrip(
            style = tapeCycle[index % tapeCycle.size],
            width = 64.dp,
            height = 16.dp,
            rotationDegrees = if (index % 2 == 0) -2.2f else 2.0f,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = 18.dp, y = (-6).dp)
        )
    }
}

@Composable
private fun DailyQuestTitleColumn(
    quest: DailyQuestDefinition,
    showClaimButton: Boolean,
    languageCode: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Column(
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = modifier
    ) {
        Text(
            text = quest.resolveTitle(languageCode, L10n.text(quest.titleKey, languageCode)),
            style = PeelTypography.handwritten(18f),
            color = colors.ink,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )

        if (!showClaimButton) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 15.dp)
                Text(
                    text = "+${quest.rewardFish}",
                    style = PeelTypography.fishDigits.copy(
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold
                    ),
                    color = colors.inkSecondary
                )
            }
        }
    }
}

@Composable
private fun AchievementRowCard(
    achievement: AchievementDefinition,
    index: Int,
    currentProgress: Int,
    claimed: Boolean,
    busy: Boolean,
    anchorId: String,
    flightController: PeelFlightController,
    languageCode: String,
    onClaim: () -> Unit
) {
    val colors = Palette.current
    val unlocked = currentProgress >= achievement.targetCount
    val ratio = (currentProgress.toFloat() / max(1, achievement.targetCount).toFloat()).coerceIn(0f, 1f)
    val cardBg = if (claimed) colors.sageSoft.copy(alpha = 0.65f) else colors.paperCream

    DeckledPaperCard(
        seed = index * 13 + 29,
        containerColor = cardBg,
        contentPadding = PaddingValues(top = 16.dp, start = 14.dp, end = 14.dp, bottom = 14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            StickerArtwork(
                assetKey = achievement.assetKey,
                size = 54.dp,
                modifier = Modifier.graphicsLayer { alpha = if (unlocked) 1f else 0.58f }
            )

            Column(
                verticalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = achievement.resolveTitle(languageCode, L10n.text(achievement.titleKey, languageCode)),
                    style = PeelTypography.handwritten(18f),
                    color = colors.ink,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )

                AchievementProgressBarRow(
                    current = min(currentProgress, achievement.targetCount),
                    target = achievement.targetCount,
                    ratio = ratio,
                    unlocked = unlocked
                )
            }

            when {
                claimed -> QuestStatusStamp(
                    text = L10n.text("progress.quests.claimed", languageCode),
                    active = true
                )
                unlocked -> StitchedPillButton(
                    text = L10n.format("progress.quests.claim", languageCode, achievement.rewardFish),
                    onClick = onClaim,
                    role = StitchedPillRole.PRIMARY,
                    compact = true,
                    enabled = !busy,
                    trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                    modifier = Modifier.flightAnchor(anchorId, flightController)
                )
                else -> AchievementLockedRewardPill(rewardFish = achievement.rewardFish)
            }
        }
    }
}

@Composable
private fun AchievementProgressBarRow(
    current: Int,
    target: Int,
    ratio: Float,
    unlocked: Boolean
) {
    val colors = Palette.current
    val fillColor = if (unlocked) colors.waxSage else colors.lavender

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Box(
            modifier = Modifier
                .weight(1f)
                .height(7.dp)
                .clip(CircleShape)
                .background(colors.elevated)
        ) {
            if (ratio > 0f) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(ratio.coerceAtLeast(0.08f))
                        .height(7.dp)
                        .clip(CircleShape)
                        .background(fillColor)
                )
            }
        }

        Text(
            text = "$current/$target",
            style = PeelTypography.fishDigits.copy(fontSize = 11.sp, fontWeight = FontWeight.SemiBold),
            color = colors.inkTertiary,
            maxLines = 1
        )
    }
}

@Composable
private fun AchievementLockedRewardPill(rewardFish: Int) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier
            .defaultMinSize(minHeight = 40.dp)
            .clip(CircleShape)
            .background(colors.canvas)
            .border(BorderStroke(0.8.dp, colors.stitchLine.copy(alpha = 0.55f)), CircleShape)
            .padding(horizontal = 10.dp, vertical = 6.dp)
    ) {
        StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 15.dp)
        Text(
            text = "+$rewardFish",
            style = PeelTypography.fishDigits.copy(fontSize = 13.sp, fontWeight = FontWeight.SemiBold),
            color = colors.inkTertiary,
            maxLines = 1
        )
    }
}

@Composable
private fun QuestStatusStamp(
    text: String,
    active: Boolean
) {
    val colors = Palette.current
    val bg = if (active) colors.sageSoft else colors.canvas
    val fg = if (active) colors.waxSage else colors.inkTertiary
    val strokeColor = if (active) {
        colors.waxSage.copy(alpha = 0.65f)
    } else {
        colors.stitchLine.copy(alpha = 0.55f)
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .defaultMinSize(minHeight = 40.dp)
            .clip(CircleShape)
            .background(bg)
            .drawBehind {
                val r = size.height * 0.5f
                drawRoundRect(
                    color = strokeColor,
                    cornerRadius = CornerRadius(r, r),
                    style = Stroke(
                        width = 1.dp.toPx(),
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 2.5.dp.toPx()))
                    )
                )
            }
            .padding(horizontal = 10.dp, vertical = 6.dp)
    ) {
        Text(
            text = text,
            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Bold),
            color = fg,
            maxLines = 1
        )
    }
}

private fun resolveDailyQuestIcon(kind: DailyQuestKind): String = when (kind) {
    DailyQuestKind.WRITE_JOURNAL -> UIStickerAsset.NAV_JOURNAL.key
    DailyQuestKind.MOOD_CHECK_IN -> "stk_mood_happy"
    DailyQuestKind.PLACE_STICKER -> UIStickerAsset.TOOL_STICKER.key
    DailyQuestKind.CARE_PENGUIN -> "stk_ui_feed_bowl"
    DailyQuestKind.EXTRA_JOURNAL -> "stk_mood_writing"
}
