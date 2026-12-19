package com.peelpage.penguinjournal.feature.journal

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Lock
import androidx.compose.ui.draw.alpha
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelDockTab
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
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
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.ActivityCatalog
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.catalog.MoodEntry
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.policy.MoodStickerPolicy
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QuickCheckInSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    pureJarDropOnly: Boolean,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val flight = LocalFlightController.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode

    val selectedMoods = remember { mutableStateListOf<String>() }
    val selectedActivities = remember { mutableStateListOf<String>() }
    var quickNote by remember { mutableStateOf("") }
    var isSaving by remember { mutableStateOf(false) }
    val ownedStickerKeys = remember(appState) {
        JournalOwnershipResolver.allOwnedStickerKeys(appState)
    }

    fun isMoodOwned(stickerId: String): Boolean =
        MoodStickerPolicy.isFreeMood(stickerId) || ownedStickerKeys.contains(stickerId)

    val saveTitle = if (selectedMoods.size > 1) {
        L10n.format("journal.checkin.saveCount", lang, selectedMoods.size)
    } else {
        L10n.text("journal.checkin.save", lang)
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = !pureJarDropOnly),
        containerColor = colors.canvas
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 18.dp, vertical = 4.dp)
            ) {
                Text(
                    text = L10n.text("common.cancel", lang),
                    style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    modifier = Modifier
                        .clickable {
                            PeelHaptics.soft(context, 0.5f)
                            onDismiss()
                        }
                        .padding(vertical = 8.dp, horizontal = 4.dp)
                )
                Text(
                    text = L10n.text("journal.checkin.title", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.weight(1f)
                )
                Box(modifier = Modifier.size(width = 48.dp, height = 1.dp))
            }

            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 18.dp, vertical = 10.dp)
            ) {
                QuickCheckInMoodSection(
                    selectedMoods = selectedMoods,
                    pureJarDropOnly = pureJarDropOnly,
                    lang = lang,
                    isMoodOwned = ::isMoodOwned,
                    onToggleMood = { moodId ->
                        if (!isMoodOwned(moodId)) {
                            PeelHaptics.soft(context, 0.55f)
                            val owningPack = appState.catalogPacks.firstOrNull { pack ->
                                pack.items.any { it.itemKey == moodId }
                            }
                            if (owningPack != null) {
                                onDismiss()
                                callbacks.onOpenShopItem(owningPack.id)
                            } else {
                                callbacks.onShowToast(
                                    L10n.text("mood.lockedHint", lang),
                                    moodId,
                                    null,
                                    null
                                )
                            }
                            return@QuickCheckInMoodSection
                        }
                        PeelHaptics.selection(context)
                        if (selectedMoods.contains(moodId)) {
                            selectedMoods.remove(moodId)
                        } else {
                            selectedMoods.add(moodId)
                        }
                    }
                )

                if (!pureJarDropOnly) {
                    QuickCheckInActivitySection(
                        selectedActivities = selectedActivities,
                        lang = lang,
                        onToggleActivity = { actId ->
                            PeelHaptics.soft(context, 0.6f)
                            if (selectedActivities.contains(actId)) {
                                selectedActivities.remove(actId)
                            } else {
                                if (selectedActivities.size >= 3) {
                                    selectedActivities.removeAt(0)
                                }
                                selectedActivities.add(actId)
                            }
                        }
                    )

                    QuickCheckInNoteSection(
                        quickNote = quickNote,
                        lang = lang,
                        onQuickNoteChange = { quickNote = it }
                    )
                }
            }

            HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.45f), thickness = 0.8.dp)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(colors.paperCream.copy(alpha = 0.96f))
                    .padding(horizontal = 18.dp, vertical = 12.dp)
            ) {
                StitchedPillButton(
                    text = saveTitle,
                    enabled = selectedMoods.isNotEmpty() && !isSaving,
                    role = StitchedPillRole.PRIMARY,
                    fullWidth = true,
                    trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                    onClick = {
                        if (isSaving || selectedMoods.isEmpty()) return@StitchedPillButton
                        isSaving = true
                        val moodsSnapshot = selectedMoods.toList()
                        val actsSnapshot = selectedActivities.toList()
                        val noteSnapshot = quickNote
                        scope.launch {
                            val checkInResult = runCatching {
                                appStore.recordQuickMoodCheckIn(
                                    moodIds = moodsSnapshot,
                                    activities = actsSnapshot,
                                    quickNote = noteSnapshot,
                                    pureJarDropOnly = pureJarDropOnly
                                )
                            }.getOrNull()
                            isSaving = false

                            if (checkInResult == null || checkInResult.moodIds.isEmpty()) {
                                callbacks.onShowToast(
                                    L10n.text("editor.saveFailed", lang),
                                    null,
                                    null,
                                    null
                                )
                                return@launch
                            }

                            PeelHaptics.celebrate(context)
                            SoundPlayer.play(EditorSFX.STICKER_DROP)

                            val targetJarAnchor = if (flight.anchorCenter(FlightAnchorID.MOOD_JAR) != null) {
                                FlightAnchorID.MOOD_JAR
                            } else {
                                FlightAnchorID.DOCK_CALENDAR
                            }
                            checkInResult.moodIds.take(5).forEachIndexed { idx, moodKey ->
                                flight.launchSticker(
                                    assetKey = moodKey,
                                    fromAnchor = FlightAnchorID.DOCK_COMPOSE,
                                    toAnchor = targetJarAnchor,
                                    delayMs = idx * 110L
                                )
                            }
                            if (checkInResult.fishEarned > 0) {
                                val coins = (checkInResult.fishEarned / 10).coerceIn(1, 4)
                                flight.launchFish(
                                    fromAnchor = FlightAnchorID.DOCK_COMPOSE,
                                    toAnchor = FlightAnchorID.FISH_CHIP,
                                    count = coins
                                )
                            }

                            val toastMsg = if (checkInResult.fishEarned > 0) {
                                L10n.format("journal.checkin.savedJar", lang, checkInResult.fishEarned)
                            } else {
                                L10n.text("journal.checkin.savedJarNoFish", lang)
                            }
                            val currentMonth = DateKeys.month(DateKeys.day(System.currentTimeMillis()))
                            callbacks.onShowToast(
                                toastMsg,
                                checkInResult.moodIds.firstOrNull(),
                                L10n.text("journal.checkin.viewJar", lang)
                            ) {
                                callbacks.onSwitchTab(PeelDockTab.CALENDAR)
                                callbacks.onOpenMoodJar(currentMonth)
                            }
                            onDismiss()
                        }
                    }
                )
            }
        }
    }
}

@Composable
private fun QuickCheckInMoodSection(
    selectedMoods: List<String>,
    pureJarDropOnly: Boolean,
    lang: String,
    isMoodOwned: (String) -> Boolean,
    onToggleMood: (String) -> Unit
) {
    val colors = Palette.current
    Box(modifier = Modifier.padding(top = 6.dp)) {
        DeckledPaperCard(
            seed = 13,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(
                top = if (pureJarDropOnly) 18.dp else 22.dp,
                start = 16.dp,
                end = 16.dp,
                bottom = if (pureJarDropOnly) 14.dp else 18.dp
            )
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = L10n.text("journal.checkin.moodPrompt", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink
                )
                for (rowMoods in MoodCatalog.all.chunked(4)) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        for (mood in rowMoods) {
                            QuickCheckInMoodCell(
                                mood = mood,
                                isSelected = selectedMoods.contains(mood.stickerId),
                                isLocked = !isMoodOwned(mood.stickerId),
                                pureJarDropOnly = pureJarDropOnly,
                                lang = lang,
                                onClick = { onToggleMood(mood.stickerId) },
                                modifier = Modifier.weight(1f)
                            )
                        }
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.BUTTER,
            width = 92.dp,
            height = 20.dp,
            rotationDegrees = -1.6f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun QuickCheckInMoodCell(
    mood: MoodEntry,
    isSelected: Boolean,
    isLocked: Boolean,
    pureJarDropOnly: Boolean,
    lang: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val quiet = LocalQuietMode.current
    val scale by animateFloatAsState(
        targetValue = if (isSelected) 1.07f else 1.0f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "moodScale"
    )

    val bgColor = when {
        isSelected && mood.stickerId == "stk_mood_shy" -> colors.coral.copy(alpha = 0.24f)
        isSelected && mood.stickerId == "stk_mood_sleepy" -> colors.glacierSoft
        isSelected -> colors.byTokenName(mood.colorName)
        mood.stickerId == "stk_mood_shy" -> colors.coral.copy(alpha = 0.09f)
        mood.stickerId == "stk_mood_sleepy" -> colors.glacierSoft.copy(alpha = 0.45f)
        else -> colors.canvas
    }
    val borderColor = when {
        isSelected && mood.stickerId == "stk_mood_shy" -> colors.coral
        isSelected -> colors.lavender
        mood.stickerId == "stk_mood_shy" -> colors.coral.copy(alpha = 0.45f)
        mood.stickerId == "stk_mood_sleepy" -> colors.polar.copy(alpha = 0.50f)
        else -> colors.stitchLine.copy(alpha = 0.6f)
    }
    val cellShape = RoundedCornerShape(15.dp)

    Box(
        modifier = modifier
            .defaultMinSize(minHeight = if (pureJarDropOnly) 72.dp else 78.dp)
            .clip(cellShape)
            .background(bgColor)
            .clickable(onClick = onClick)
    ) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val r = 15.dp.toPx()
            val strokeStyle = if (isSelected) {
                Stroke(width = 1.8.dp.toPx())
            } else {
                Stroke(
                    width = 1.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                )
            }
            drawRoundRect(
                color = borderColor,
                cornerRadius = CornerRadius(r, r),
                style = strokeStyle
            )
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier
                .align(Alignment.Center)
                .padding(horizontal = 4.dp, vertical = 6.dp)
        ) {
            StickerArtwork(
                assetKey = mood.stickerId,
                size = 46.dp,
                modifier = Modifier
                    .alpha(if (isLocked) 0.58f else 1f)
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                    }
            )
            Text(
                text = L10n.text(mood.titleKey, lang),
                style = PeelTypography.body(
                    sizeSp = 11.5f,
                    weight = if (isSelected) FontWeight.Bold else FontWeight.SemiBold
                ),
                color = if (isSelected) colors.ink else colors.inkSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        if (isLocked) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(4.dp)
                    .size(18.dp)
                    .clip(CircleShape)
                    .background(colors.lavenderSoft)
                    .border(0.8.dp, colors.lavender.copy(alpha = 0.6f), CircleShape)
            ) {
                Icon(
                    imageVector = Icons.Default.Lock,
                    contentDescription = null,
                    tint = colors.ink,
                    modifier = Modifier.size(10.dp)
                )
            }
        }

        if (mood.stickerId == "stk_mood_sleepy" || mood.stickerId == "stk_mood_shy") {
            val isSleepy = mood.stickerId == "stk_mood_sleepy"
            val charmTint = if (isSleepy) colors.lavender else colors.coral
            Box(
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(4.dp)
                    .clip(CircleShape)
                    .background(colors.paperCream.copy(alpha = 0.95f))
                    .border(0.8.dp, charmTint.copy(alpha = 0.45f), CircleShape)
                    .padding(3.dp)
            ) {
                Icon(
                    imageVector = if (isSleepy) Icons.Default.Bedtime else Icons.Default.Favorite,
                    contentDescription = null,
                    tint = charmTint,
                    modifier = Modifier.size(10.dp)
                )
            }
        }

        if (isSelected) {
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = null,
                tint = if (mood.stickerId == "stk_mood_shy") colors.coral else colors.lavender,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(4.dp)
                    .size(16.dp)
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun QuickCheckInActivitySection(
    selectedActivities: List<String>,
    lang: String,
    onToggleActivity: (String) -> Unit
) {
    val colors = Palette.current
    Box(modifier = Modifier.padding(top = 4.dp)) {
        DeckledPaperCard(
            seed = 29,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 22.dp, start = 16.dp, end = 16.dp, bottom = 18.dp)
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = L10n.text("journal.checkin.activityPrompt", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(9.dp),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    for (act in ActivityCatalog.all) {
                        val isSelected = selectedActivities.contains(act.id)
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(7.dp),
                            modifier = Modifier
                                .height(44.dp)
                                .clip(CircleShape)
                                .background(if (isSelected) colors.sageSoft else colors.canvas)
                                .border(
                                    width = if (isSelected) 1.2.dp else 0.85.dp,
                                    color = if (isSelected) colors.waxSage else colors.stitchLine.copy(alpha = 0.65f),
                                    shape = CircleShape
                                )
                                .clickable { onToggleActivity(act.id) }
                                .padding(start = 9.dp, end = 13.dp)
                        ) {
                            StickerArtwork(assetKey = act.stickerId, size = 26.dp)
                            Text(
                                text = L10n.text(act.titleKey, lang),
                                style = PeelTypography.body(
                                    sizeSp = 14f,
                                    weight = if (isSelected) FontWeight.Bold else FontWeight.SemiBold
                                ),
                                color = colors.ink,
                                maxLines = 1
                            )
                        }
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 88.dp,
            height = 20.dp,
            rotationDegrees = 1.4f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun QuickCheckInNoteSection(
    quickNote: String,
    lang: String,
    onQuickNoteChange: (String) -> Unit
) {
    val colors = Palette.current
    DeckledPaperCard(
        seed = 41,
        containerColor = colors.surface,
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp)
    ) {
        Row(
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            StickerImageView(
                asset = UIStickerAsset.TOOL_FONT,
                size = 24.dp,
                modifier = Modifier
                    .padding(top = 4.dp)
                    .graphicsLayer { rotationZ = -4f }
            )
            Box(
                modifier = Modifier
                    .weight(1f)
                    .defaultMinSize(minHeight = 46.dp)
            ) {
                if (quickNote.isEmpty()) {
                    Text(
                        text = L10n.text("editor.placeholder", lang),
                        style = PeelTypography.handwrittenNote,
                        color = colors.inkTertiary
                    )
                }
                BasicTextField(
                    value = quickNote,
                    onValueChange = onQuickNoteChange,
                    maxLines = 3,
                    textStyle = PeelTypography.handwrittenNote.copy(color = colors.ink),
                    cursorBrush = SolidColor(colors.lavender),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }
    }
}
