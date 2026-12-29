package com.peelpage.penguinjournal.feature.journal

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.Air
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Create
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.automirrored.filled.StickyNote2
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.CollageComboEntry
import com.peelpage.penguinjournal.core.data.store.CustomStickerEntry
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperBackground
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.AmbientTrack
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.JournalTypeface
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.catalog.PaperThemeCatalog
import com.peelpage.penguinjournal.core.domain.catalog.PromptCatalog
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.policy.FontPolicy
import com.peelpage.penguinjournal.core.domain.policy.PaperPolicy
import com.peelpage.penguinjournal.core.domain.policy.PromptPolicy
import com.peelpage.penguinjournal.core.domain.pricing.PurchaseBlock
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

@Composable
private fun EditorSheetHeader(
    title: String,
    lang: String,
    onClose: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(
            text = L10n.text("common.close", lang),
            style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            modifier = Modifier
                .clickable {
                    PeelHaptics.soft(context)
                    onClose()
                }
                .padding(vertical = 8.dp, horizontal = 4.dp)
        )
        Text(
            text = title,
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            textAlign = TextAlign.Center,
            modifier = Modifier.weight(1f)
        )
        Spacer(modifier = Modifier.width(48.dp))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorMoodSheet(
    currentMoodId: String,
    appState: PeelAppState,
    onSelectOwnedMood: (String) -> Unit,
    onSelectLockedMood: (StickerItem) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val lang = appState.languageCode
    val ownedKeys = remember(appState) { JournalOwnershipResolver.allOwnedStickerKeys(appState) }

    val moodItems = remember(appState.catalogPacks) {
        val baseMoods = MoodCatalog.all.map { StickerItem(itemKey = it.stickerId) }
        val extraCatalogMoods = appState.catalogPacks
            .flatMap { it.items }
            .filter { it.itemKey.startsWith("stk_mood_") }
        (baseMoods + extraCatalogMoods).distinctBy { it.itemKey }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.mood", lang),
                lang = lang,
                onClose = onDismiss
            )

            for (row in moodItems.chunked(3)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    for (item in row) {
                        val selected = item.itemKey == currentMoodId
                        val isOwned = ownedKeys.contains(item.itemKey)
                        val shape = RoundedCornerShape(16.dp)
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(shape)
                                .background(
                                    if (selected) colors.lavenderSoft.copy(alpha = 0.55f) else colors.paperCream
                                )
                                .border(
                                    width = if (selected) 1.6.dp else 1.dp,
                                    color = if (selected) colors.lavender else colors.stitchLine.copy(alpha = 0.55f),
                                    shape = shape
                                )
                                .clickable {
                                    PeelHaptics.selection(context)
                                    if (isOwned) {
                                        onSelectOwnedMood(item.itemKey)
                                    } else {
                                        onSelectLockedMood(item)
                                    }
                                    onDismiss()
                                }
                                .padding(vertical = 10.dp, horizontal = 6.dp)
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(6.dp),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                StickerArtwork(
                                    assetKey = item.itemKey,
                                    remoteUrl = item.resolvedRemoteUrl,
                                    size = 64.dp,
                                    modifier = Modifier.alpha(if (isOwned) 1f else 0.78f)
                                )
                                Text(
                                    text = L10n.text(MoodCatalog.titleKey(item.itemKey), lang),
                                    style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                                    color = if (isOwned) colors.ink else colors.inkSecondary,
                                    textAlign = TextAlign.Center,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            if (!isOwned) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .clip(CircleShape)
                                        .background(colors.lavenderSoft)
                                        .padding(horizontal = 6.dp, vertical = 2.dp)
                                ) {
                                    Icon(
                                        imageVector = Icons.Default.Lock,
                                        contentDescription = null,
                                        tint = colors.lavender,
                                        modifier = Modifier.size(9.dp)
                                    )
                                    Text(
                                        text = L10n.text("editor.preview", lang),
                                        style = PeelTypography.caption(sizeSp = 9.5f, weight = FontWeight.Bold),
                                        color = colors.lavender
                                    )
                                }
                            }
                        }
                    }
                    repeat(3 - row.size) {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorPaperSheet(
    currentThemeId: String,
    isPro: Boolean,
    lang: String,
    onSelectTheme: (String) -> Unit,
    onLockedPaperTapped: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.paper", lang),
                lang = lang,
                onClose = onDismiss
            )

            for (row in PaperThemeCatalog.all.chunked(2)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    for (paper in row) {
                        val isFree = PaperPolicy.freeThemeIDs.contains(paper.id)
                        val locked = PaperPolicy.isLocked(paper.id, isPro)
                        val selected = currentThemeId == paper.id
                        val cardShape = RoundedCornerShape(16.dp)
                        val previewShape = RoundedCornerShape(12.dp)

                        Column(
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier
                                .weight(1f)
                                .clip(cardShape)
                                .background(
                                    if (selected) colors.sageSoft.copy(alpha = 0.42f) else colors.paperCream
                                )
                                .border(
                                    width = if (selected) 1.5.dp else 1.dp,
                                    color = if (selected) {
                                        colors.waxSage.copy(alpha = 0.85f)
                                    } else {
                                        colors.stitchLine.copy(alpha = 0.55f)
                                    },
                                    shape = cardShape
                                )
                                .clickable {
                                    PeelHaptics.selection(context)
                                    if (locked) {
                                        onLockedPaperTapped()
                                    } else {
                                        SoundPlayer.play(EditorSFX.PAGE_PEEL)
                                        onSelectTheme(paper.id)
                                        onDismiss()
                                    }
                                }
                                .padding(10.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(88.dp)
                                    .clip(previewShape)
                                    .border(1.dp, colors.stitchLine.copy(alpha = 0.72f), previewShape)
                            ) {
                                PaperBackground(
                                    themeId = paper.id,
                                    modifier = Modifier.matchParentSize()
                                )
                                if (locked) {
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.TopEnd)
                                            .padding(6.dp)
                                            .clip(CircleShape)
                                            .background(colors.lavenderSoft.copy(alpha = 0.95f))
                                            .border(0.8.dp, colors.lavender.copy(alpha = 0.55f), CircleShape)
                                            .padding(horizontal = 7.dp, vertical = 2.5.dp)
                                    ) {
                                        Text(
                                            text = "Pro",
                                            style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.Bold),
                                            color = colors.lavender
                                        )
                                    }
                                } else if (isFree && !isPro) {
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.TopEnd)
                                            .padding(6.dp)
                                            .clip(CircleShape)
                                            .background(colors.sageSoft.copy(alpha = 0.95f))
                                            .border(0.8.dp, colors.waxSage.copy(alpha = 0.45f), CircleShape)
                                            .padding(horizontal = 7.dp, vertical = 2.5.dp)
                                    ) {
                                        Text(
                                            text = L10n.text("shop.free", lang),
                                            style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.Bold),
                                            color = colors.waxSage
                                        )
                                    }
                                }
                            }

                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(
                                    text = L10n.text(paper.titleKey, lang),
                                    style = PeelTypography.body(
                                        sizeSp = 14f,
                                        weight = if (selected) FontWeight.SemiBold else FontWeight.Medium
                                    ),
                                    color = colors.ink,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                if (selected) {
                                    Icon(
                                        imageVector = Icons.Default.CheckCircle,
                                        contentDescription = null,
                                        tint = colors.waxSage,
                                        modifier = Modifier.size(16.dp)
                                    )
                                }
                            }
                        }
                    }
                    if (row.size == 1) {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorTypeSheet(
    initialFontId: String,
    initialFontSize: Double,
    initialLineSpacing: Double,
    showLineSpacing: Boolean,
    isPro: Boolean,
    lang: String,
    onApplyTypography: (fontId: String, fontSize: Double, lineSpacing: Double) -> Unit,
    onOpenPaywall: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var activeFontId by remember(initialFontId) { mutableStateOf(initialFontId) }
    var activeSize by remember(initialFontSize) { mutableFloatStateOf(initialFontSize.toFloat()) }
    var activeSpacing by remember(initialLineSpacing) { mutableFloatStateOf(initialLineSpacing.toFloat()) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.font", lang),
                lang = lang,
                onClose = onDismiss
            )

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for (face in JournalTypeface.entries) {
                    val locked = FontPolicy.isLocked(face.id, isPro)
                    val selected = activeFontId == face.id
                    val rowShape = RoundedCornerShape(14.dp)
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .defaultMinSize(minHeight = 46.dp)
                            .clip(rowShape)
                            .background(if (selected) colors.sageSoft.copy(alpha = 0.45f) else colors.paperCream)
                            .border(
                                width = if (selected) 1.4.dp else 1.dp,
                                color = if (selected) {
                                    colors.waxSage.copy(alpha = 0.7f)
                                } else {
                                    colors.stitchLine.copy(alpha = 0.55f)
                                },
                                shape = rowShape
                            )
                            .clickable {
                                PeelHaptics.selection(context)
                                if (locked) {
                                    onDismiss()
                                    onOpenPaywall()
                                } else {
                                    activeFontId = face.id
                                    onApplyTypography(face.id, activeSize.toDouble(), activeSpacing.toDouble())
                                }
                            }
                            .padding(horizontal = 14.dp)
                    ) {
                        Text(
                            text = L10n.text(face.titleKey, lang),
                            style = PeelTypography.journalFont(
                                fontId = face.id,
                                sizeSp = 16f,
                                isBold = selected
                            ),
                            color = colors.ink,
                            modifier = Modifier.weight(1f)
                        )
                        if (locked) {
                            Box(
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(colors.lavenderSoft)
                                    .padding(horizontal = 8.dp, vertical = 3.dp)
                            ) {
                                Text(
                                    text = "Pro",
                                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Bold),
                                    color = colors.lavender
                                )
                            }
                        } else if (selected) {
                            Box(
                                modifier = Modifier
                                    .size(9.dp)
                                    .clip(CircleShape)
                                    .background(colors.waxSage)
                            )
                        }
                    }
                }
            }

            val boxShape = RoundedCornerShape(16.dp)
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(boxShape)
                    .background(colors.paperCream)
                    .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), boxShape)
                    .padding(14.dp)
            ) {
                val sizeRange = if (showLineSpacing) 14f..24f else 12f..32f
                val sizeSteps = if (showLineSpacing) 9 else 19
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        text = L10n.text("editor.size", lang),
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        text = activeSize.roundToInt().toString(),
                        style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                        color = colors.inkSecondary
                    )
                }
                Slider(
                    value = activeSize.coerceIn(sizeRange.start, sizeRange.endInclusive),
                    onValueChange = { next ->
                        val rounded = next.roundToInt().toFloat()
                        activeSize = rounded
                        onApplyTypography(activeFontId, rounded.toDouble(), activeSpacing.toDouble())
                    },
                    valueRange = sizeRange,
                    steps = sizeSteps,
                    colors = SliderDefaults.colors(
                        thumbColor = colors.lavender,
                        activeTrackColor = colors.lavender
                    )
                )

                if (showLineSpacing) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = L10n.text("editor.spacing", lang),
                            style = PeelTypography.cardTitle,
                            color = colors.ink,
                            modifier = Modifier.weight(1f)
                        )
                        Text(
                            text = activeSpacing.roundToInt().toString(),
                            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary
                        )
                    }
                    Slider(
                        value = activeSpacing.coerceIn(4f, 16f),
                        onValueChange = { next ->
                            val rounded = next.roundToInt().toFloat()
                            activeSpacing = rounded
                            onApplyTypography(activeFontId, activeSize.toDouble(), rounded.toDouble())
                        },
                        valueRange = 4f..16f,
                        steps = 11,
                        colors = SliderDefaults.colors(
                            thumbColor = colors.lavender,
                            activeTrackColor = colors.lavender
                        )
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorPromptSheet(
    isPro: Boolean,
    lang: String,
    onInsertPrompt: (String) -> Unit,
    onLockedPromptTapped: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.prompt", lang),
                lang = lang,
                onClose = onDismiss
            )

            PromptCatalog.keys.forEachIndexed { index, key ->
                val locked = PromptPolicy.isLocked(index, isPro)
                val rowShape = RoundedCornerShape(16.dp)
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 52.dp)
                        .clip(rowShape)
                        .background(colors.paperCream)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.6f), rowShape)
                        .clickable {
                            PeelHaptics.selection(context)
                            if (locked) {
                                onLockedPromptTapped()
                            } else {
                                onInsertPrompt("\n${L10n.text(key, lang)}\n")
                                onDismiss()
                            }
                        }
                        .padding(horizontal = 16.dp, vertical = 14.dp)
                ) {
                    Text(
                        text = L10n.text(key, lang),
                        style = PeelTypography.handwrittenNote,
                        color = colors.ink,
                        modifier = Modifier.weight(1f)
                    )
                    if (locked) {
                        Box(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(colors.lavenderSoft)
                                .padding(horizontal = 8.dp, vertical = 3.dp)
                        ) {
                            Text(
                                text = "Pro",
                                style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Bold),
                                color = colors.lavender
                            )
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
internal fun EditorStickersSheet(
    appState: PeelAppState,
    onSelectCatalogItem: (StickerItem, Boolean) -> Unit,
    onSelectCustomSticker: (CustomStickerEntry) -> Unit,
    onImportCustomUri: (Uri) -> Unit,
    onDeleteCustomSticker: (CustomStickerEntry) -> Unit,
    onOpenPaywall: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val lang = appState.languageCode
    val ownedKeys = remember(appState) { JournalOwnershipResolver.allOwnedStickerKeys(appState) }
    val ownedGacha = remember(appState) { JournalOwnershipResolver.ownedGachaItems(appState) }

    val customPicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            onImportCustomUri(uri)
            onDismiss()
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.stickers", lang),
                lang = lang,
                onClose = onDismiss
            )

            CustomStickerSection(
                customStickers = appState.customStickers,
                isPro = appState.isPro,
                lang = lang,
                onPickPng = {
                    customPicker.launch(
                        PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                    )
                },
                onOpenPaywall = {
                    onDismiss()
                    onOpenPaywall()
                },
                onSelectCustom = { custom ->
                    PeelHaptics.soft(context)
                    onSelectCustomSticker(custom)
                    onDismiss()
                },
                onDeleteCustom = onDeleteCustomSticker
            )

            if (ownedGacha.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = L10n.text("editor.gachaStickers.title", lang),
                            style = PeelTypography.cardTitle,
                            color = colors.ink,
                            modifier = Modifier.weight(1f)
                        )
                        OwnedBadgePill(lang = lang)
                    }
                    for (row in ownedGacha.chunked(3)) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            for (gacha in row) {
                                val assetKey = JournalOwnershipResolver.resolvedGachaAssetKey(gacha)
                                val cellShape = RoundedCornerShape(16.dp)
                                Column(
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(5.dp),
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(cellShape)
                                        .background(colors.paperCream)
                                        .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), cellShape)
                                        .clickable {
                                            PeelHaptics.soft(context)
                                            onSelectCatalogItem(
                                                StickerItem(itemKey = assetKey, sortOrder = gacha.sortOrder),
                                                false
                                            )
                                            onDismiss()
                                        }
                                        .padding(8.dp)
                                ) {
                                    StickerArtwork(assetKey = assetKey, size = 62.dp)
                                    Text(
                                        text = gacha.title(lang),
                                        style = PeelTypography.caption(sizeSp = 11f, weight = FontWeight.Medium),
                                        color = colors.inkSecondary,
                                        textAlign = TextAlign.Center,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                            repeat(3 - row.size) {
                                Spacer(modifier = Modifier.weight(1f))
                            }
                        }
                    }
                }
            }

            for (pack in appState.catalogPacks) {
                val isPackOwned = appState.ownedPackIds.contains(pack.id)
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = pack.title(lang),
                            style = PeelTypography.cardTitle,
                            color = colors.ink,
                            modifier = Modifier.weight(1f)
                        )
                        if (isPackOwned) {
                            OwnedBadgePill(lang = lang)
                        }
                    }

                    for (row in pack.items.chunked(3)) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            for (item in row) {
                                val isOwned = isPackOwned || ownedKeys.contains(item.itemKey)
                                val cellShape = RoundedCornerShape(16.dp)
                                Column(
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(6.dp),
                                    modifier = Modifier
                                        .weight(1f)
                                        .defaultMinSize(minHeight = if (isOwned) 86.dp else 96.dp)
                                        .clip(cellShape)
                                        .background(colors.paperCream)
                                        .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), cellShape)
                                        .clickable {
                                            PeelHaptics.soft(context)
                                            onSelectCatalogItem(item, !isOwned)
                                            onDismiss()
                                        }
                                        .padding(8.dp)
                                ) {
                                    StickerArtwork(
                                        assetKey = item.itemKey,
                                        remoteUrl = item.resolvedRemoteUrl,
                                        size = 64.dp
                                    )
                                    if (!isOwned) {
                                        Text(
                                            text = L10n.text("editor.preview", lang),
                                            style = PeelTypography.caption(sizeSp = 11f, weight = FontWeight.SemiBold),
                                            color = colors.inkSecondary,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                            repeat(3 - row.size) {
                                Spacer(modifier = Modifier.weight(1f))
                            }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CustomStickerSection(
    customStickers: List<CustomStickerEntry>,
    isPro: Boolean,
    lang: String,
    onPickPng: () -> Unit,
    onOpenPaywall: () -> Unit,
    onSelectCustom: (CustomStickerEntry) -> Unit,
    onDeleteCustom: (CustomStickerEntry) -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                text = L10n.text("editor.customStickers.title", lang),
                style = PeelTypography.cardTitle,
                color = colors.ink,
                modifier = Modifier.weight(1f)
            )
            if (isPro) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                    modifier = Modifier
                        .clickable {
                            PeelHaptics.selection(context)
                            onPickPng()
                        }
                        .padding(vertical = 6.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.AddCircle,
                        contentDescription = null,
                        tint = colors.waxSage,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        text = L10n.text("editor.customStickers.import", lang),
                        style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                        color = colors.waxSage
                    )
                }
            } else {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                    modifier = Modifier
                        .clickable {
                            PeelHaptics.selection(context)
                            onOpenPaywall()
                        }
                        .padding(vertical = 6.dp)
                ) {
                    StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 18.dp)
                    Text(
                        text = L10n.text("editor.customStickers.pro", lang),
                        style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                        color = colors.lavender
                    )
                }
            }
        }

        if (customStickers.isNotEmpty()) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.horizontalScroll(rememberScrollState())
            ) {
                for (entry in customStickers) {
                    var showDeleteMenu by remember { mutableStateOf(false) }
                    val shape = RoundedCornerShape(14.dp)
                    Box(
                        modifier = Modifier
                            .clip(shape)
                            .background(colors.paperCream)
                            .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), shape)
                            .combinedClickable(
                                onClick = { onSelectCustom(entry) },
                                onLongClick = {
                                    PeelHaptics.selection(context)
                                    showDeleteMenu = true
                                }
                            )
                            .padding(6.dp)
                    ) {
                        StickerArtwork(assetKey = entry.uri, size = 64.dp)
                        DropdownMenu(
                            expanded = showDeleteMenu,
                            onDismissRequest = { showDeleteMenu = false },
                            containerColor = colors.paperCream
                        ) {
                            DropdownMenuItem(
                                text = { Text(L10n.text("common.delete", lang), color = colors.coral) },
                                onClick = {
                                    showDeleteMenu = false
                                    onDeleteCustom(entry)
                                }
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun OwnedBadgePill(lang: String) {
    val colors = Palette.current
    Box(
        modifier = Modifier
            .clip(CircleShape)
            .background(colors.sageSoft)
            .padding(horizontal = 9.dp, vertical = 3.dp)
    ) {
        Text(
            text = L10n.text("editor.owned", lang),
            style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.SemiBold),
            color = colors.waxSage
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorCheckoutSheet(
    neededPacks: List<StickerPack>,
    appStore: PeelAppStore,
    appState: PeelAppState,
    onPackUnlocked: (StickerPack) -> Unit,
    onRemoveLockedAndSave: () -> Unit,
    onOpenPaywall: () -> Unit,
    onShowInsufficientToast: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode
    var isPurchasing by remember { mutableStateOf(false) }

    ModalBottomSheet(
        onDismissRequest = { if (!isPurchasing) onDismiss() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            Text(
                text = L10n.text("checkout.title", lang),
                style = PeelTypography.sectionTitle,
                color = colors.ink
            )

            for (pack in neededPacks) {
                val quote = appStore.quotePack(pack)
                val insufficient = quote.block == PurchaseBlock.INSUFFICIENT_FISH
                val unavailable = quote.block == PurchaseBlock.UNAVAILABLE

                DeckledPaperCard(
                    seed = kotlin.math.abs(pack.id.hashCode() % 97) + 3,
                    containerColor = colors.paperCream,
                    contentPadding = PaddingValues(14.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(
                            text = pack.title(lang),
                            style = PeelTypography.cardTitle,
                            color = colors.ink
                        )
                        if (insufficient) {
                            Text(
                                text = L10n.format("checkout.short", lang, quote.finalPrice - appState.fishBalance),
                                style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                                color = colors.coral
                            )
                        }
                        StitchedPillButton(
                            text = L10n.format("checkout.fish", lang, quote.finalPrice),
                            enabled = !isPurchasing && !insufficient && !unavailable,
                            role = StitchedPillRole.PRIMARY,
                            fullWidth = true,
                            trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key,
                            onClick = {
                                if (isPurchasing) return@StitchedPillButton
                                if (quote.block == PurchaseBlock.PRO_REQUIRED) {
                                    onDismiss()
                                    onOpenPaywall()
                                    return@StitchedPillButton
                                }
                                isPurchasing = true
                                scope.launch {
                                    val bought = appStore.purchaseStickerPack(pack)
                                    isPurchasing = false
                                    if (bought) {
                                        SoundPlayer.play(EditorSFX.CHIME)
                                        onPackUnlocked(pack)
                                    } else {
                                        onShowInsufficientToast()
                                    }
                                }
                            }
                        )
                        if (!appState.isPro) {
                            StitchedPillButton(
                                text = L10n.text("checkout.pro", lang),
                                onClick = {
                                    onDismiss()
                                    onOpenPaywall()
                                },
                                role = StitchedPillRole.CREAM,
                                fullWidth = true
                            )
                        }
                    }
                }
            }

            StitchedPillButton(
                text = L10n.text("checkout.remove", lang),
                enabled = !isPurchasing,
                onClick = onRemoveLockedAndSave,
                role = StitchedPillRole.CREAM,
                fullWidth = true
            )

            StitchedPillButton(
                text = L10n.text("common.cancel", lang),
                enabled = !isPurchasing,
                onClick = onDismiss,
                role = StitchedPillRole.CREAM,
                fullWidth = true
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorCombosSheet(
    currentCanvas: CanvasDocument,
    combos: List<CollageComboEntry>,
    lang: String,
    onSaveCombo: (String) -> Unit,
    onApplyCombo: (CollageComboEntry) -> Unit,
    onDeleteCombo: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var showNameDialog by remember { mutableStateOf(false) }
    var comboName by remember { mutableStateOf("") }

    val hasReusableItems = remember(currentCanvas) {
        currentCanvas.items.any { it.attachmentId == null && it.isPreviewLocked != true }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.combos.title", lang),
                lang = lang,
                onClose = onDismiss
            )

            StitchedPillButton(
                text = L10n.text("editor.combos.saveCurrent", lang),
                enabled = hasReusableItems,
                role = if (hasReusableItems) StitchedPillRole.SAGE else StitchedPillRole.CREAM,
                fullWidth = true,
                onClick = {
                    comboName = ""
                    showNameDialog = true
                }
            )

            Text(
                text = L10n.text("editor.combos.saved", lang),
                style = PeelTypography.cardTitle,
                color = colors.ink
            )

            if (combos.isEmpty()) {
                DeckledPaperCard(
                    seed = 19,
                    containerColor = colors.paperCream,
                    contentPadding = PaddingValues(16.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        text = L10n.text("editor.combos.empty", lang),
                        style = PeelTypography.body(sizeSp = 14.5f),
                        color = colors.inkSecondary
                    )
                }
            } else {
                for (combo in combos) {
                    val rowShape = RoundedCornerShape(16.dp)
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(rowShape)
                            .background(colors.paperCream)
                            .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), rowShape)
                            .padding(horizontal = 14.dp, vertical = 10.dp)
                    ) {
                        Column(
                            verticalArrangement = Arrangement.spacedBy(3.dp),
                            modifier = Modifier
                                .weight(1f)
                                .clickable {
                                    PeelHaptics.selection(context)
                                    onApplyCombo(combo)
                                    onDismiss()
                                }
                        ) {
                            Text(
                                text = combo.name,
                                style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                                color = colors.ink
                            )
                            Text(
                                text = L10n.format("editor.combos.count", lang, combo.items.size),
                                style = PeelTypography.body(sizeSp = 12.5f),
                                color = colors.inkSecondary
                            )
                        }
                        Icon(
                            imageVector = Icons.Default.AddCircle,
                            contentDescription = null,
                            tint = colors.waxSage,
                            modifier = Modifier
                                .size(22.dp)
                                .clickable {
                                    PeelHaptics.selection(context)
                                    onApplyCombo(combo)
                                    onDismiss()
                                }
                        )
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(36.dp)
                                .clip(CircleShape)
                                .background(colors.coral.copy(alpha = 0.12f))
                                .clickable {
                                    PeelHaptics.soft(context)
                                    onDeleteCombo(combo.id)
                                }
                        ) {
                            Icon(
                                imageVector = Icons.Default.DeleteOutline,
                                contentDescription = L10n.text("common.delete", lang),
                                tint = colors.coral,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    }
                }
            }
        }
    }

    if (showNameDialog) {
        AlertDialog(
            onDismissRequest = { showNameDialog = false },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("editor.combos.nameTitle", lang), color = colors.ink) },
            text = {
                val fieldShape = RoundedCornerShape(12.dp)
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 44.dp)
                        .clip(fieldShape)
                        .background(colors.canvas)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.7f), fieldShape)
                        .padding(horizontal = 12.dp, vertical = 8.dp)
                ) {
                    if (comboName.isEmpty()) {
                        Text(
                            text = L10n.text("editor.combos.namePlaceholder", lang),
                            style = PeelTypography.body(sizeSp = 15f),
                            color = colors.inkTertiary
                        )
                    }
                    BasicTextField(
                        value = comboName,
                        onValueChange = { comboName = it },
                        singleLine = true,
                        textStyle = PeelTypography.body(sizeSp = 15f).copy(color = colors.ink),
                        cursorBrush = SolidColor(colors.lavender),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showNameDialog = false
                        onSaveCombo(comboName)
                    }
                ) {
                    Text(L10n.text("common.save", lang), color = colors.lavender, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showNameDialog = false }) {
                    Text(L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            }
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun TemplatePickerSheet(
    templates: List<JournalTemplate>,
    isPro: Boolean,
    lang: String,
    onApplyTemplate: (JournalTemplate) -> Unit,
    onOpenPaywall: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.templates", lang),
                lang = lang,
                onClose = onDismiss
            )

            for (template in templates) {
                val locked = template.isPro && !isPro
                val rowShape = RoundedCornerShape(16.dp)
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(rowShape)
                        .background(colors.surface)
                        .border(1.dp, colors.line, rowShape)
                        .clickable {
                            PeelHaptics.selection(context)
                            if (locked) {
                                onDismiss()
                                onOpenPaywall()
                            } else {
                                onApplyTemplate(template)
                                onDismiss()
                            }
                        }
                        .padding(14.dp)
                ) {
                    StickerArtwork(assetKey = template.effectiveArtworkKey, size = 52.dp)
                    Column(
                        verticalArrangement = Arrangement.spacedBy(3.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text(
                                text = template.title(lang),
                                style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.SemiBold),
                                color = colors.ink
                            )
                            if (locked) {
                                Box(
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(colors.lavenderSoft)
                                        .padding(horizontal = 6.dp, vertical = 2.dp)
                                ) {
                                    Text(
                                        text = "Pro",
                                        style = PeelTypography.caption(sizeSp = 11f, weight = FontWeight.Bold),
                                        color = colors.lavender
                                    )
                                }
                            }
                        }
                    }
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = null,
                        tint = colors.inkTertiary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorLayersSheet(
    items: List<CanvasItem>,
    appState: PeelAppState,
    onMoveLayer: (id: String, toFront: Boolean) -> Unit,
    onRemoveLayer: (CanvasItem) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val sorted = remember(items) { items.sortedByDescending { it.zIndex } }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.layers", lang),
                lang = lang,
                onClose = onDismiss
            )

            if (sorted.isEmpty()) {
                Text(
                    text = L10n.text("editor.layersEmpty", lang),
                    style = PeelTypography.body(sizeSp = 15.5f),
                    color = colors.inkSecondary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 24.dp)
                )
            } else {
                for (item in sorted) {
                    var menuOpen by remember { mutableStateOf(false) }
                    val rowShape = RoundedCornerShape(14.dp)
                    Box {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .defaultMinSize(minHeight = 52.dp)
                                .clip(rowShape)
                                .background(colors.paperCream)
                                .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), rowShape)
                                .clickable { menuOpen = true }
                                .padding(horizontal = 14.dp)
                        ) {
                            LayerRowThumbnail(item = item)
                            Text(
                                text = resolveLayerSemanticTitle(item, appState, lang),
                                style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.Medium),
                                color = colors.ink,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            Icon(
                                imageVector = Icons.Default.MoreHoriz,
                                contentDescription = null,
                                tint = colors.inkTertiary
                            )
                        }

                        DropdownMenu(
                            expanded = menuOpen,
                            onDismissRequest = { menuOpen = false },
                            containerColor = colors.paperCream
                        ) {
                            DropdownMenuItem(
                                text = { Text(L10n.text("editor.front", lang), color = colors.ink) },
                                onClick = {
                                    menuOpen = false
                                    onMoveLayer(item.id, true)
                                }
                            )
                            DropdownMenuItem(
                                text = { Text(L10n.text("editor.back", lang), color = colors.ink) },
                                onClick = {
                                    menuOpen = false
                                    onMoveLayer(item.id, false)
                                }
                            )
                            DropdownMenuItem(
                                text = { Text(L10n.text("common.delete", lang), color = colors.coral) },
                                onClick = {
                                    menuOpen = false
                                    onRemoveLayer(item)
                                }
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LayerRowThumbnail(item: CanvasItem) {
    val colors = Palette.current
    val customUri = item.stickerImageURL?.takeIf { it.startsWith("local-custom://") }
    when {
        customUri != null -> StickerArtwork(assetKey = customUri, size = 34.dp)
        item.type == "washi_tape" || item.stickerId?.startsWith("tape_") == true -> {
            WashiTapeStrip(style = WashiTapeStyle.SAGE_GRID, width = 34.dp, height = 14.dp)
        }
        !item.stickerId.isNullOrBlank() -> {
            StickerArtwork(
                assetKey = item.stickerId.orEmpty(),
                remoteUrl = item.stickerImageURL,
                size = 34.dp
            )
        }
        item.type == "text_box" -> {
            Icon(
                imageVector = Icons.Default.TextFields,
                contentDescription = null,
                tint = colors.lavender,
                modifier = Modifier.size(24.dp)
            )
        }
        item.type == "polaroid_photo" -> {
            Icon(
                imageVector = Icons.Default.Image,
                contentDescription = null,
                tint = colors.inkSecondary,
                modifier = Modifier.size(24.dp)
            )
        }
        else -> {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.StickyNote2,
                contentDescription = null,
                tint = colors.inkSecondary,
                modifier = Modifier.size(24.dp)
            )
        }
    }
}

private fun resolveLayerSemanticTitle(
    item: CanvasItem,
    appState: PeelAppState,
    lang: String
): String {
    val stickerWord = L10n.text("editor.layer.sticker", lang)
    return when (item.type) {
        "polaroid_photo" -> L10n.text("editor.photo", lang)
        "text_box" -> item.caption?.trim()?.takeIf { it.isNotEmpty() }
            ?: L10n.text("editor.textBox.layer", lang)
        "sticky_note" -> item.caption?.trim()?.takeIf { it.isNotEmpty() }
            ?: L10n.text("editor.note", lang)
        "washi_tape" -> L10n.text("shop.category.washi_tape", lang)
        else -> {
            val sid = item.stickerId.orEmpty()
            when {
                sid.isBlank() -> stickerWord
                sid.startsWith("tape_") -> L10n.text("shop.category.washi_tape", lang)
                sid.startsWith("custom_") -> L10n.text("editor.customStickers.title", lang)
                MoodCatalog.all.any { it.stickerId == sid } ->
                    "$stickerWord · ${L10n.text(MoodCatalog.titleKey(sid), lang)}"
                else -> {
                    val gacha = appState.shopItems.firstOrNull {
                        it.id == sid || JournalOwnershipResolver.resolvedGachaAssetKey(it) == sid
                    }
                    gacha?.title(lang) ?: stickerWord
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorSoundSheet(
    quietMode: Boolean,
    lang: String,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val activeAmbient by SoundPlayer.activeAmbient.collectAsState()
    val sfxEnabled by SoundPlayer.sfxEnabled.collectAsState()

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            EditorSheetHeader(
                title = L10n.text("editor.sound.title", lang),
                lang = lang,
                onClose = onDismiss
            )

            if (quietMode) {
                val noticeShape = RoundedCornerShape(16.dp)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(noticeShape)
                        .background(colors.lavenderSoft.copy(alpha = 0.45f))
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.6f), noticeShape)
                        .padding(14.dp)
                ) {
                    Text(
                        text = L10n.text("editor.sound.quietNotice", lang),
                        style = PeelTypography.body(sizeSp = 14.5f),
                        color = colors.inkSecondary
                    )
                }
            }

            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.alpha(if (quietMode) 0.55f else 1f)
            ) {
                Text(
                    text = L10n.text("editor.sound.ambient", lang),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )
                for (track in AmbientTrack.entries) {
                    val isActive = activeAmbient == track
                    val rowShape = RoundedCornerShape(16.dp)
                    val icon = when (track) {
                        AmbientTrack.FIREPLACE -> Icons.Default.LocalFireDepartment
                        AmbientTrack.SNOWFALL -> Icons.Default.AcUnit
                        AmbientTrack.PENCIL -> Icons.Default.Create
                        AmbientTrack.GLACIER_WIND -> Icons.Default.Air
                        AmbientTrack.CAFE -> Icons.Default.LocalCafe
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .defaultMinSize(minHeight = 48.dp)
                            .clip(rowShape)
                            .background(
                                if (isActive) colors.sageSoft.copy(alpha = 0.42f) else colors.paperCream
                            )
                            .border(
                                width = if (isActive) 1.4.dp else 1.dp,
                                color = if (isActive) {
                                    colors.waxSage.copy(alpha = 0.7f)
                                } else {
                                    colors.stitchLine.copy(alpha = 0.55f)
                                },
                                shape = rowShape
                            )
                            .clickable(enabled = !quietMode) {
                                PeelHaptics.selection(context)
                                SoundPlayer.toggleAmbient(track)
                            }
                            .padding(horizontal = 14.dp)
                    ) {
                        Icon(
                            imageVector = icon,
                            contentDescription = null,
                            tint = if (isActive) colors.waxSage else colors.inkSecondary,
                            modifier = Modifier.size(20.dp)
                        )
                        Text(
                            text = L10n.text(track.titleKey, lang),
                            style = PeelTypography.body(
                                sizeSp = 16f,
                                weight = if (isActive) FontWeight.SemiBold else FontWeight.Normal
                            ),
                            color = colors.ink,
                            modifier = Modifier.weight(1f)
                        )
                        if (isActive) {
                            Box(
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(colors.sageSoft)
                                    .padding(horizontal = 10.dp, vertical = 4.dp)
                            ) {
                                Text(
                                    text = L10n.text("editor.sound.active", lang),
                                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                                    color = colors.waxSage
                                )
                            }
                        }
                    }
                }
            }

            val sfxShape = RoundedCornerShape(16.dp)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 50.dp)
                    .alpha(if (quietMode) 0.55f else 1f)
                    .clip(sfxShape)
                    .background(colors.paperCream)
                    .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), sfxShape)
                    .padding(horizontal = 14.dp, vertical = 6.dp)
            ) {
                Text(
                    text = L10n.text("editor.sound.sfx", lang),
                    style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.Medium),
                    color = colors.ink,
                    modifier = Modifier.weight(1f)
                )
                Switch(
                    checked = sfxEnabled,
                    enabled = !quietMode,
                    onCheckedChange = { enabled ->
                        SoundPlayer.setSfxEnabled(context, enabled)
                        if (enabled) {
                            SoundPlayer.play(EditorSFX.STICKER_DROP)
                        }
                    },
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = colors.stickerWhite,
                        checkedTrackColor = colors.waxSage
                    )
                )
            }
        }
    }
}
