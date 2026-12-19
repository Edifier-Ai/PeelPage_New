package com.peelpage.penguinjournal.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigPropOverride
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinGrowthStage
import kotlinx.coroutines.launch

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun OnboardingOverlay(
    appStore: PeelAppStore,
    onCompletedWriteFirstPage: (initialStickerKey: String) -> Unit,
    onCompletedSkipToJournal: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()

    val suggestions = remember(lang) {
        when {
            lang.startsWith("zh") -> listOf("皮皮", "糯米", "小砾", "雪球")
            lang.startsWith("ja") -> listOf("ピップ", "モチ", "コイシ", "ユキ")
            lang.startsWith("ko") -> listOf("핍", "모찌", "조약돌", "눈송이")
            else -> listOf("Pip", "Mochi", "Pebble", "Snowy")
        }
    }

    var step by remember { mutableIntStateOf(0) }
    var nameInput by remember(suggestions) { mutableStateOf(suggestions.first()) }
    val resolvedName = nameInput.trim().ifEmpty { suggestions.first() }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .fillMaxSize()
            .background(colors.paperCream)
    ) {
        PaperGrainOverlay(opacity = 0.045f)

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .widthIn(max = 520.dp)
                .padding(24.dp)
        ) {
            Spacer(modifier = Modifier.height(12.dp))

            when (step) {
                0 -> {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(18.dp)
                    ) {
                        InteractivePenguinView(
                            baseState = PenguinAnimState.WAVING,
                            stageOverride = PenguinGrowthStage.CHICK,
                            outfitSlotsOverride = mapOf("neck" to "outfit_neck_sage"),
                            size = 162.dp,
                            allowDrag = false,
                            allowWander = false
                        )
                        Text(
                            text = L10n.text("penguin.onboarding.adoptTitle", lang),
                            style = PeelTypography.pageTitle,
                            color = colors.ink,
                            textAlign = TextAlign.Center
                        )
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .widthIn(max = 260.dp)
                                .fillMaxWidth()
                                .height(48.dp)
                                .clip(RoundedCornerShape(16.dp))
                                .background(colors.surface)
                                .drawBehind {
                                    drawRoundRect(
                                        color = colors.stitchLine,
                                        cornerRadius = CornerRadius(16.dp.toPx(), 16.dp.toPx()),
                                        style = Stroke(
                                            width = 1.4.dp.toPx(),
                                            pathEffect = PathEffect.dashPathEffect(
                                                floatArrayOf(4.dp.toPx(), 3.dp.toPx())
                                            )
                                        )
                                    )
                                }
                                .padding(horizontal = 16.dp)
                        ) {
                            BasicTextField(
                                value = nameInput,
                                onValueChange = { if (it.length <= 24) nameInput = it },
                                singleLine = true,
                                cursorBrush = SolidColor(colors.lavender),
                                textStyle = PeelTypography.cardTitle.copy(
                                    color = colors.ink,
                                    textAlign = TextAlign.Center
                                ),
                                modifier = Modifier.fillMaxWidth()
                            )
                            if (nameInput.isEmpty()) {
                                Text(
                                    text = L10n.text("penguin.onboarding.namePlaceholder", lang),
                                    style = PeelTypography.body(sizeSp = 15f),
                                    color = colors.inkTertiary
                                )
                            }
                        }

                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            suggestions.forEach { candidate ->
                                val isSelected = nameInput.trim() == candidate
                                Box(
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(if (isSelected) colors.lavenderSoft else colors.surface)
                                        .border(
                                            BorderStroke(
                                                width = if (isSelected) 1.5.dp else 1.dp,
                                                color = if (isSelected) colors.lavender else colors.line
                                            ),
                                            CircleShape
                                        )
                                        .clickable {
                                            PeelHaptics.selection(context)
                                            nameInput = candidate
                                        }
                                        .padding(horizontal = 14.dp, vertical = 8.dp)
                                ) {
                                    Text(
                                        text = candidate,
                                        style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                                        color = colors.ink
                                    )
                                }
                            }
                        }

                        Spacer(modifier = Modifier.height(6.dp))
                        StitchedPillButton(
                            text = L10n.text("penguin.onboarding.next", lang),
                            onClick = { step = 1 },
                            role = StitchedPillRole.PRIMARY,
                            modifier = Modifier.widthIn(min = 200.dp)
                        )
                    }
                }

                1 -> {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(20.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            InteractivePenguinView(
                                baseState = PenguinAnimState.HAPPY_BOUNCE,
                                stageOverride = PenguinGrowthStage.CHICK,
                                outfitSlotsOverride = mapOf("neck" to "outfit_neck_sage"),
                                size = 108.dp
                            )
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                StickerArtwork(
                                    assetKey = com.peelpage.penguinjournal.core.domain.policy.MoodStickerPolicy.DEFAULT_ONBOARDING_GIFT_STICKER_ID,
                                    size = 68.dp,
                                    modifier = Modifier.graphicsLayer { rotationZ = -5f }
                                )
                                Text(
                                    text = L10n.text("mood.happy", lang),
                                    style = PeelTypography.caption(weight = FontWeight.SemiBold),
                                    color = colors.inkSecondary
                                )
                            }
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                StickerArtwork(
                                    assetKey = "stk_badge_fish_coin",
                                    size = 68.dp,
                                    modifier = Modifier.graphicsLayer { rotationZ = 5f }
                                )
                                Text(
                                    text = "+50",
                                    style = PeelTypography.fishDigits,
                                    color = colors.ink
                                )
                            }
                        }

                        Text(
                            text = L10n.format("penguin.onboarding.giftTitle", lang, resolvedName),
                            style = PeelTypography.pageTitle,
                            color = colors.ink,
                            textAlign = TextAlign.Center
                        )
                        Text(
                            text = L10n.text("penguin.onboarding.giftBody", lang),
                            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.Medium),
                            color = colors.inkSecondary,
                            textAlign = TextAlign.Center,
                            maxLines = 1
                        )

                        StitchedPillButton(
                            text = L10n.text("penguin.onboarding.next", lang),
                            onClick = { step = 2 },
                            role = StitchedPillRole.PRIMARY,
                            modifier = Modifier.widthIn(min = 200.dp)
                        )
                    }
                }

                else -> {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(18.dp)
                    ) {
                        InteractivePenguinView(
                            baseState = PenguinAnimState.WRITING,
                            stageOverride = PenguinGrowthStage.CHICK,
                            outfitSlotsOverride = mapOf("neck" to "outfit_neck_sage"),
                            propOverride = PenguinRigPropOverride.writing,
                            size = 150.dp
                        )
                        Text(
                            text = L10n.text("penguin.onboarding.writeTitle", lang),
                            style = PeelTypography.pageTitle,
                            color = colors.ink,
                            textAlign = TextAlign.Center
                        )
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.widthIn(max = 280.dp)
                        ) {
                            StitchedPillButton(
                                text = L10n.text("penguin.onboarding.writeButton", lang),
                                onClick = {
                                    scope.launch {
                                        appStore.adoptPenguin(resolvedName)
                                        onCompletedWriteFirstPage(
                                            com.peelpage.penguinjournal.core.domain.policy.MoodStickerPolicy.DEFAULT_ONBOARDING_GIFT_STICKER_ID
                                        )
                                    }
                                },
                                role = StitchedPillRole.PRIMARY,
                                fullWidth = true
                            )
                            StitchedPillButton(
                                text = L10n.text("penguin.onboarding.skipToJournal", lang),
                                onClick = {
                                    scope.launch {
                                        appStore.adoptPenguin(resolvedName)
                                        onCompletedSkipToJournal()
                                    }
                                },
                                role = StitchedPillRole.CREAM,
                                fullWidth = true
                            )
                        }
                    }
                }
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                repeat(3) { idx ->
                    val active = idx == step
                    Box(
                        modifier = Modifier
                            .size(width = if (active) 22.dp else 8.dp, height = 8.dp)
                            .clip(CircleShape)
                            .background(if (active) colors.lavender else colors.stitchLine)
                    )
                }
            }
        }
    }
}
