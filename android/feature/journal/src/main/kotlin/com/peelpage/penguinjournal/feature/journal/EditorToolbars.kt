package com.peelpage.penguinjournal.feature.journal

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.FormatAlignLeft
import androidx.compose.material.icons.automirrored.filled.FormatAlignRight
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Checklist
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.EmojiEmotions
import androidx.compose.material.icons.filled.FormatAlignCenter
import androidx.compose.material.icons.filled.FormatBold
import androidx.compose.material.icons.filled.FormatItalic
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardHide
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.TextDecrease
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material.icons.filled.TextIncrease
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.CustomStickerEntry
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerButton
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
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

private val PouchDarkInk = Color(0xFF2B241F)
private val PouchLightPaper = Color(0xFFFCF7ED)
private val PouchStitchTan = Color(0xFFA88F73)
private val PouchWalnutDarkFill = Color(0xFF3E3127)
private val PouchWalnutDarkInk = Color(0xFFF4EBDA)
private val PouchWalnutDarkStitch = Color(0xFFB99B7B)

internal sealed interface QuickPeelPayload {
    val id: String
    val isWashiTape: Boolean

    data class Catalog(
        val item: StickerItem,
        val isLocked: Boolean
    ) : QuickPeelPayload {
        override val id: String = "cat_${item.itemKey}"
        override val isWashiTape: Boolean = item.itemKey.startsWith("tape_")
    }

    data class Custom(
        val entry: CustomStickerEntry
    ) : QuickPeelPayload {
        override val id: String = "cus_${entry.id}"
        override val isWashiTape: Boolean = false
    }
}

internal data class ActiveStickerPeelDrag(
    val payload: QuickPeelPayload,
    val rootLocationPx: Offset,
    val dragTiltDegrees: Float
)

internal fun buildQuickPeelEntries(appState: PeelAppState): List<QuickPeelPayload> {
    val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
    val gachaItems = JournalOwnershipResolver.ownedGachaItems(appState)
    val list = ArrayList<QuickPeelPayload>()
    for (custom in appState.customStickers) {
        list += QuickPeelPayload.Custom(custom)
    }
    for (gacha in gachaItems) {
        val assetKey = JournalOwnershipResolver.resolvedGachaAssetKey(gacha)
        list += QuickPeelPayload.Catalog(
            item = StickerItem(itemKey = assetKey, sortOrder = gacha.sortOrder),
            isLocked = false
        )
    }
    val allCatalog = appState.catalogPacks.flatMap { it.items }.distinctBy { it.itemKey }
    val seenKeys = HashSet<String>()
    for (item in allCatalog) {
        if (owned.contains(item.itemKey) && seenKeys.add(item.itemKey)) {
            list += QuickPeelPayload.Catalog(item = item, isLocked = false)
        }
    }
    for (postcard in appState.penguinState.postcards) {
        val landmarkId = postcard.substringBefore(":")
        val assetKey = AdventureCatalog.landmark(landmarkId)?.postcardAssetKey ?: continue
        if (seenKeys.add(assetKey)) {
            list += QuickPeelPayload.Catalog(
                item = StickerItem(itemKey = assetKey, sortOrder = 999),
                isLocked = false
            )
        }
    }
    return list
}

@Composable
internal fun EditorTopBar(
    entryDateKey: String,
    moodStickerId: String,
    isBusy: Boolean,
    lang: String,
    onClose: () -> Unit,
    onOpenMoodSheet: () -> Unit,
    onSave: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.paperCream.copy(alpha = 0.92f))
    ) {
        PaperGrainOverlay(opacity = 0.035f, modifier = Modifier.matchParentSize())

        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .padding(horizontal = 12.dp, vertical = 6.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy((-8).dp)
                ) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .defaultMinSize(minHeight = 44.dp)
                            .clickable(enabled = !isBusy) {
                                PeelHaptics.soft(context, 0.5f)
                                onClose()
                            }
                    ) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .defaultMinSize(minHeight = 38.dp)
                                .shadow(3.dp, CircleShape, ambientColor = colors.shadow.copy(alpha = 0.12f))
                                .clip(CircleShape)
                                .background(colors.paperCream.copy(alpha = 0.96f))
                                .border(1.dp, colors.stitchLine.copy(alpha = 0.55f), CircleShape)
                                .padding(start = 12.dp, end = 16.dp)
                        ) {
                            Text(
                                text = L10n.text("common.close", lang),
                                style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Medium),
                                color = colors.ink,
                                maxLines = 1
                            )
                        }
                    }

                    StickerButton(
                        assetKey = moodStickerId,
                        contentDescriptionText = L10n.text("editor.mood", lang),
                        iconSize = 42.dp,
                        tiltDegrees = -4f,
                        onClick = {
                            if (!isBusy) {
                                PeelHaptics.selection(context)
                                onOpenMoodSheet()
                            }
                        }
                    )
                }

                Text(
                    text = JournalDateFormatter.editorHeaderDate(entryDateKey, lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .weight(1f)
                        .padding(horizontal = 4.dp)
                )

                StitchedPillButton(
                    text = L10n.text("editor.done", lang),
                    onClick = onSave,
                    role = StitchedPillRole.PRIMARY,
                    compact = true,
                    enabled = !isBusy,
                    trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key
                )
            }

            HorizontalDivider(
                color = colors.stitchLine.copy(alpha = 0.45f),
                thickness = 0.8.dp
            )
        }
    }
}

@Composable
internal fun DictationLiveBanner(
    partialTranscript: String,
    isOnDevice: Boolean = true,
    lang: String,
    onStop: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.paperCream.copy(alpha = 0.95f))
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp)
        ) {
            Icon(
                imageVector = Icons.Default.GraphicEq,
                contentDescription = null,
                tint = colors.coral,
                modifier = Modifier.size(18.dp)
            )
            Text(
                text = partialTranscript.ifBlank {
                    L10n.text(
                        if (isOnDevice) "editor.dictation.listening" else "dictation.listeningSystem",
                        lang
                    )
                },
                style = PeelTypography.body(sizeSp = 13.5f),
                color = colors.ink,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = L10n.text("editor.dictation.stop", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.coral,
                modifier = Modifier
                    .clickable {
                        PeelHaptics.soft(context)
                        onStop()
                    }
                    .padding(horizontal = 6.dp, vertical = 6.dp)
            )
        }
        HorizontalDivider(color = colors.coral.copy(alpha = 0.35f), thickness = 1.dp)
    }
}

@Composable
internal fun TextPlacementBanner(
    lang: String,
    onCancel: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.lavenderSoft.copy(alpha = 0.65f))
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 6.dp)
        ) {
            Icon(
                imageVector = Icons.Default.TextFields,
                contentDescription = null,
                tint = colors.lavender,
                modifier = Modifier.size(18.dp)
            )
            Text(
                text = L10n.text("editor.textBox.placeHint", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Medium),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = L10n.text("common.cancel", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.lavender,
                modifier = Modifier
                    .clickable {
                        PeelHaptics.soft(context)
                        onCancel()
                    }
                    .padding(horizontal = 6.dp, vertical = 6.dp)
            )
        }
        HorizontalDivider(color = colors.lavender.copy(alpha = 0.40f), thickness = 1.dp)
    }
}

@Composable
internal fun CompactBodyKeyboardToolbar(
    isTitleFocused: Boolean,
    isBoldActive: Boolean,
    isItalicActive: Boolean,
    isListening: Boolean,
    canUndo: Boolean,
    lang: String,
    onOpenTypeSheet: () -> Unit,
    onToggleBold: () -> Unit,
    onToggleItalic: () -> Unit,
    onToggleChecklist: () -> Unit,
    onStartPlaceText: () -> Unit,
    onPickPhoto: () -> Unit,
    onOpenStickers: () -> Unit,
    onToggleDictation: () -> Unit,
    onUndo: () -> Unit,
    onDismissKeyboard: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(44.dp)
            .shadow(4.dp, ambientColor = colors.shadow.copy(alpha = 0.12f))
            .background(colors.paperCream.copy(alpha = 0.97f))
    ) {
        PaperGrainOverlay(opacity = 0.04f, seed = 41L, modifier = Modifier.matchParentSize())

        Column(modifier = Modifier.fillMaxSize()) {
            HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.55f), thickness = 0.8.dp)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 10.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                    modifier = Modifier
                        .weight(1f)
                        .horizontalScroll(rememberScrollState())
                ) {
                    ToolbarIconButton(
                        icon = Icons.Default.TextFields,
                        label = L10n.text("editor.font", lang),
                        onClick = onOpenTypeSheet
                    )
                    if (!isTitleFocused) {
                        ToolbarIconButton(
                            icon = Icons.Default.FormatBold,
                            label = L10n.text("editor.format.bold", lang),
                            isActive = isBoldActive,
                            onClick = onToggleBold
                        )
                        ToolbarIconButton(
                            icon = Icons.Default.FormatItalic,
                            label = L10n.text("editor.format.italic", lang),
                            isActive = isItalicActive,
                            onClick = onToggleItalic
                        )
                        ToolbarIconButton(
                            icon = Icons.Default.Checklist,
                            label = L10n.text("editor.checklist", lang),
                            onClick = onToggleChecklist
                        )
                    }
                    ToolbarIconButton(
                        icon = Icons.Default.Edit,
                        label = L10n.text("editor.textBox.add", lang),
                        onClick = onStartPlaceText
                    )
                    ToolbarIconButton(
                        icon = Icons.Default.Image,
                        label = L10n.text("editor.photo", lang),
                        onClick = onPickPhoto
                    )
                    ToolbarIconButton(
                        icon = Icons.Default.EmojiEmotions,
                        label = L10n.text("editor.stickers", lang),
                        onClick = onOpenStickers
                    )
                    DictationToolbarIconButton(
                        isListening = isListening,
                        lang = lang,
                        onClick = onToggleDictation
                    )
                }

                if (canUndo) {
                    ToolbarIconButton(
                        icon = Icons.AutoMirrored.Filled.Undo,
                        label = L10n.text("editor.undo", lang),
                        onClick = onUndo
                    )
                }

                val dismissLabel = L10n.text("editor.keyboard.dismiss", lang)
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .defaultMinSize(minWidth = 42.dp, minHeight = 34.dp)
                        .clip(CircleShape)
                        .background(colors.lavenderSoft.copy(alpha = 0.78f))
                        .border(1.dp, colors.lavender.copy(alpha = 0.55f), CircleShape)
                        .semantics {
                            role = Role.Button
                            contentDescription = dismissLabel
                        }
                        .clickable {
                            PeelHaptics.soft(context, 0.45f)
                            onDismissKeyboard()
                        }
                        .padding(horizontal = 10.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.KeyboardHide,
                        contentDescription = null,
                        tint = colors.ink,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }
        }
    }
}

@Composable
internal fun SelectedTextBoxStyleBar(
    item: CanvasItem,
    defaultFontSize: Double,
    lang: String,
    onEditClicked: () -> Unit,
    onMutateItem: ((CanvasItem) -> CanvasItem) -> Unit,
    onOpenFontSheet: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(18.dp)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(50.dp)
            .shadow(6.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.16f))
            .clip(shape)
            .background(colors.paperCream.copy(alpha = 0.97f))
    ) {
        PaperGrainOverlay(opacity = 0.045f, seed = 61L, modifier = Modifier.matchParentSize())
        Canvas(modifier = Modifier.matchParentSize()) {
            val r = 18.dp.toPx()
            drawRoundRect(
                color = colors.stitchLine.copy(alpha = 0.68f),
                cornerRadius = CornerRadius(r, r),
                style = Stroke(
                    width = 1.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()))
                )
            )
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxSize()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 12.dp)
        ) {
            FreeTextStyleControlsRow(
                item = item,
                defaultFontSize = defaultFontSize,
                includeEditButton = true,
                lang = lang,
                onEditClicked = onEditClicked,
                onMutateItem = onMutateItem,
                onOpenFontSheet = onOpenFontSheet
            )
        }
    }
}

@Composable
internal fun FreeTextKeyboardToolbar(
    item: CanvasItem,
    defaultFontSize: Double,
    isListening: Boolean,
    lang: String,
    onMutateItem: ((CanvasItem) -> CanvasItem) -> Unit,
    onOpenFontSheet: () -> Unit,
    onToggleDictation: () -> Unit,
    onDone: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(46.dp)
            .shadow(4.dp, ambientColor = colors.shadow.copy(alpha = 0.12f))
            .background(colors.paperCream.copy(alpha = 0.97f))
    ) {
        PaperGrainOverlay(opacity = 0.04f, seed = 47L, modifier = Modifier.matchParentSize())

        Column(modifier = Modifier.fillMaxSize()) {
            HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.55f), thickness = 0.8.dp)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 10.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .weight(1f)
                        .horizontalScroll(rememberScrollState())
                ) {
                    FreeTextStyleControlsRow(
                        item = item,
                        defaultFontSize = defaultFontSize,
                        includeEditButton = false,
                        lang = lang,
                        onEditClicked = {},
                        onMutateItem = onMutateItem,
                        onOpenFontSheet = onOpenFontSheet
                    )
                }

                DictationToolbarIconButton(
                    isListening = isListening,
                    lang = lang,
                    onClick = onToggleDictation
                )

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .defaultMinSize(minHeight = 32.dp)
                        .clip(CircleShape)
                        .background(colors.lavenderSoft.copy(alpha = 0.85f))
                        .border(1.dp, colors.lavender.copy(alpha = 0.60f), CircleShape)
                        .clickable {
                            PeelHaptics.soft(context, 0.45f)
                            onDone()
                        }
                        .padding(horizontal = 11.dp, vertical = 6.dp)
                ) {
                    Text(
                        text = L10n.text("common.done", lang),
                        style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                        color = colors.ink
                    )
                }
            }
        }
    }
}

@Composable
private fun FreeTextStyleControlsRow(
    item: CanvasItem,
    defaultFontSize: Double,
    includeEditButton: Boolean,
    lang: String,
    onEditClicked: () -> Unit,
    onMutateItem: ((CanvasItem) -> CanvasItem) -> Unit,
    onOpenFontSheet: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val backdrop = FreeTextBackdropStyle.resolved(item)
    val activeInk = FreeTextInkToken.resolved(item)
    val alignment = FreeTextAlignment.resolved(item)
    val currentSize = item.fontSize ?: defaultFontSize

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        if (includeEditButton) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .height(32.dp)
                    .clip(CircleShape)
                    .background(colors.lavenderSoft.copy(alpha = 0.85f))
                    .border(1.dp, colors.lavender.copy(alpha = 0.65f), CircleShape)
                    .clickable {
                        PeelHaptics.selection(context)
                        onEditClicked()
                    }
                    .padding(horizontal = 10.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.Edit,
                    contentDescription = null,
                    tint = colors.ink,
                    modifier = Modifier.size(13.dp)
                )
                Text(
                    text = L10n.text("editor.textBox.edit", lang),
                    style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1
                )
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            for (style in FreeTextBackdropStyle.entries) {
                val isSelected = backdrop == style
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .height(28.dp)
                        .clip(CircleShape)
                        .background(
                            if (isSelected) {
                                colors.lavenderSoft.copy(alpha = 0.80f)
                            } else {
                                colors.canvas.copy(alpha = 0.55f)
                            }
                        )
                        .border(
                            width = 0.9.dp,
                            color = if (isSelected) {
                                colors.lavender.copy(alpha = 0.65f)
                            } else {
                                colors.stitchLine.copy(alpha = 0.40f)
                            },
                            shape = CircleShape
                        )
                        .clickable {
                            PeelHaptics.selection(context)
                            onMutateItem { it.copy(frameStyleId = style.rawValue) }
                        }
                        .padding(horizontal = 8.dp)
                ) {
                    Text(
                        text = L10n.text(style.titleKey, lang),
                        style = PeelTypography.body(
                            sizeSp = 11.5f,
                            weight = if (isSelected) FontWeight.Bold else FontWeight.Medium
                        ),
                        color = if (isSelected) colors.lavender else colors.inkSecondary,
                        maxLines = 1
                    )
                }
            }
        }

        VerticalDivider(
            color = colors.stitchLine.copy(alpha = 0.45f),
            modifier = Modifier.height(20.dp)
        )

        Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            for (token in FreeTextInkToken.entries) {
                val isSelected = activeInk == token
                val swatchColor = token.resolveColor(colors)
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(width = 28.dp, height = 34.dp)
                        .clickable {
                            PeelHaptics.selection(context)
                            onMutateItem { it.copy(textColorToken = token.rawValue) }
                        }
                ) {
                    Box(
                        modifier = Modifier
                            .size(20.dp)
                            .clip(CircleShape)
                            .background(swatchColor)
                            .border(
                                width = if (isSelected) 2.dp else 0.8.dp,
                                color = if (isSelected) colors.lavender else colors.stitchLine.copy(alpha = 0.55f),
                                shape = CircleShape
                            )
                    )
                }
            }
        }

        VerticalDivider(
            color = colors.stitchLine.copy(alpha = 0.45f),
            modifier = Modifier.height(20.dp)
        )

        ToolbarIconButton(
            icon = Icons.Default.TextDecrease,
            label = L10n.text("editor.size", lang),
            onClick = {
                onMutateItem { it.copy(fontSize = max(12.0, currentSize - 2.0)) }
            }
        )
        ToolbarIconButton(
            icon = Icons.Default.TextIncrease,
            label = L10n.text("editor.size", lang),
            onClick = {
                onMutateItem { it.copy(fontSize = min(32.0, currentSize + 2.0)) }
            }
        )
        ToolbarIconButton(
            icon = Icons.Default.TextFields,
            label = L10n.text("editor.font", lang),
            onClick = onOpenFontSheet
        )
        ToolbarIconButton(
            icon = Icons.Default.FormatBold,
            label = L10n.text("editor.format.bold", lang),
            isActive = item.isBold == true,
            onClick = {
                onMutateItem { it.copy(isBold = !(it.isBold ?: false)) }
            }
        )
        ToolbarIconButton(
            icon = Icons.Default.FormatItalic,
            label = L10n.text("editor.format.italic", lang),
            isActive = item.isItalic == true,
            onClick = {
                onMutateItem { it.copy(isItalic = !(it.isItalic ?: false)) }
            }
        )

        val alignIcon = when (alignment) {
            FreeTextAlignment.LEADING -> Icons.AutoMirrored.Filled.FormatAlignLeft
            FreeTextAlignment.CENTER -> Icons.Default.FormatAlignCenter
            FreeTextAlignment.TRAILING -> Icons.AutoMirrored.Filled.FormatAlignRight
        }
        ToolbarIconButton(
            icon = alignIcon,
            label = alignment.rawValue,
            onClick = {
                onMutateItem { it.copy(textAlignment = alignment.next.rawValue) }
            }
        )
    }
}

@Composable
private fun ToolbarIconButton(
    icon: ImageVector,
    label: String,
    isActive: Boolean = false,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val activeShape = RoundedCornerShape(8.dp)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(width = 34.dp, height = 44.dp)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable {
                PeelHaptics.selection(context)
                onClick()
            }
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(34.dp)
                .then(
                    if (isActive) {
                        Modifier
                            .clip(activeShape)
                            .background(colors.lavenderSoft.copy(alpha = 0.80f))
                    } else {
                        Modifier
                    }
                )
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = if (isActive) colors.lavender else colors.ink,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
private fun DictationToolbarIconButton(
    isListening: Boolean,
    lang: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val label = L10n.text("editor.dictation", lang)
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(width = 34.dp, height = 44.dp)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable(onClick = onClick)
    ) {
        if (isListening) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .background(colors.coral.copy(alpha = 0.18f))
            )
        }
        Icon(
            imageVector = if (isListening) Icons.Default.GraphicEq else Icons.Default.Mic,
            contentDescription = null,
            tint = if (isListening) colors.coral else colors.ink,
            modifier = Modifier.size(18.dp)
        )
    }
}

@Composable
internal fun QuickPeelStickerTray(
    entries: List<QuickPeelPayload>,
    activePeelDrag: ActiveStickerPeelDrag?,
    lang: String,
    onTapPlace: (QuickPeelPayload) -> Unit,
    onPeelStart: (ActiveStickerPeelDrag) -> Unit,
    onPeelMove: (ActiveStickerPeelDrag) -> Unit,
    onPeelEnd: (QuickPeelPayload, Offset) -> Unit,
    onOpenAllStickers: () -> Unit,
    onCollapse: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current
    val shape = RoundedCornerShape(18.dp)
    val expandInk = if (colors.isDark) colors.waxSage else Color(0xFF305E38)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .shadow(6.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.15f))
            .clip(shape)
            .background(colors.paperCream.copy(alpha = 0.96f))
    ) {
        PaperGrainOverlay(opacity = 0.045f, seed = 73L, modifier = Modifier.matchParentSize())
        Canvas(modifier = Modifier.matchParentSize()) {
            val r = 18.dp.toPx()
            drawRoundRect(
                color = colors.stitchLine.copy(alpha = 0.68f),
                cornerRadius = CornerRadius(r, r),
                style = Stroke(
                    width = 1.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()))
                )
            )
        }

        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 12.dp, end = 6.dp, top = 2.dp)
            ) {
                WashiTapeStrip(
                    style = WashiTapeStyle.SAGE_GRID,
                    width = 22.dp,
                    height = 12.dp,
                    rotationDegrees = -6f
                )

                Text(
                    text = L10n.text("editor.peelTray.hint", lang),
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.sageSoft.copy(alpha = if (colors.isDark) 0.94f else 0.78f))
                        .border(0.9.dp, expandInk.copy(alpha = 0.45f), CircleShape)
                        .clickable {
                            PeelHaptics.selection(context)
                            onOpenAllStickers()
                        }
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                ) {
                    Text(
                        text = L10n.text("editor.peelTray.all", lang),
                        style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                        color = expandInk,
                        maxLines = 1
                    )
                    Icon(
                        imageVector = Icons.Default.GridView,
                        contentDescription = null,
                        tint = expandInk,
                        modifier = Modifier.size(13.dp)
                    )
                }

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(36.dp)
                        .clip(CircleShape)
                        .background(colors.canvas.copy(alpha = 0.65f))
                        .clickable {
                            PeelHaptics.soft(context, 0.45f)
                            onCollapse()
                        }
                ) {
                    Icon(
                        imageVector = Icons.Default.KeyboardArrowDown,
                        contentDescription = L10n.text("common.close", lang),
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(
                        state = rememberScrollState(),
                        enabled = activePeelDrag == null
                    )
                    .padding(start = 12.dp, end = 12.dp, bottom = 8.dp)
            ) {
                for (entry in entries) {
                    QuickPeelCell(
                        payload = entry,
                        isBeingPeeled = activePeelDrag?.payload?.id == entry.id,
                        lang = lang,
                        onTapPlace = onTapPlace,
                        onPeelStart = onPeelStart,
                        onPeelMove = onPeelMove,
                        onPeelEnd = onPeelEnd
                    )
                }
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .height(52.dp)
                        .clip(RoundedCornerShape(13.dp))
                        .background(colors.lavenderSoft.copy(alpha = 0.65f))
                        .border(0.9.dp, colors.lavender.copy(alpha = 0.55f), RoundedCornerShape(13.dp))
                        .clickable {
                            PeelHaptics.selection(context)
                            onOpenAllStickers()
                        }
                        .padding(horizontal = 12.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Default.GridView,
                            contentDescription = null,
                            tint = colors.ink,
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = L10n.text("editor.tray.tryMarket", lang),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                            color = colors.ink,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun QuickPeelCell(
    payload: QuickPeelPayload,
    isBeingPeeled: Boolean,
    lang: String,
    onTapPlace: (QuickPeelPayload) -> Unit,
    onPeelStart: (ActiveStickerPeelDrag) -> Unit,
    onPeelMove: (ActiveStickerPeelDrag) -> Unit,
    onPeelEnd: (QuickPeelPayload, Offset) -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val density = LocalDensity.current
    var cellOriginInRoot by remember { mutableStateOf(Offset.Zero) }
    val latestOrigin by rememberUpdatedState(cellOriginInRoot)
    val cellShape = RoundedCornerShape(13.dp)

    val a11yName = remember(payload, lang) {
        when (payload) {
            is QuickPeelPayload.Catalog -> {
                val key = payload.item.itemKey
                if (MoodCatalog.all.any { it.stickerId == key }) {
                    L10n.text(MoodCatalog.titleKey(key), lang)
                } else {
                    key.removePrefix("stk_").replace("_", " ")
                }
            }
            is QuickPeelPayload.Custom -> L10n.text("editor.customStickers.title", lang)
        }
    }

    val scrollLockPx = with(density) { 14.dp.toPx() }
    val peelThresholdPx = with(density) { 10.dp.toPx() }
    val tapSlopPx = with(density) { 12.dp.toPx() }
    val densityScale = density.density

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(52.dp)
            .clip(cellShape)
            .background(colors.canvas.copy(alpha = if (isBeingPeeled) 0.35f else 0.72f))
            .border(
                width = 0.9.dp,
                color = colors.stitchLine.copy(alpha = if (isBeingPeeled) 0.85f else 0.48f),
                shape = cellShape
            )
            .onGloballyPositioned { coords ->
                cellOriginInRoot = coords.positionInRoot()
            }
            .semantics {
                role = Role.Button
                contentDescription = a11yName
            }
            .pointerInput(payload.id) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    var lockedAsScroll = false
                    var peeling = false
                    var lastLocalPos = down.position
                    var wasConsumedExternally = false

                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id }
                            ?: event.changes.firstOrNull()
                            ?: break
                        if (!change.pressed) {
                            lastLocalPos = change.position
                            break
                        }
                        if (change.isConsumed && !peeling) {
                            wasConsumedExternally = true
                            break
                        }

                        lastLocalPos = change.position
                        val dx = change.position.x - down.position.x
                        val dy = change.position.y - down.position.y

                        if (!peeling && !lockedAsScroll) {
                            if (abs(dx) > scrollLockPx && abs(dx) > abs(dy) * 1.15f) {
                                lockedAsScroll = true
                            } else if (dy < -peelThresholdPx && abs(dy) >= abs(dx) * 0.72f) {
                                peeling = true
                                PeelHaptics.soft(context, 0.58f)
                                SoundPlayer.play(EditorSFX.STICKER_PEEL)
                                val baseTilt = if (payload.isWashiTape) -3f else -6f
                                onPeelStart(
                                    ActiveStickerPeelDrag(
                                        payload = payload,
                                        rootLocationPx = latestOrigin + change.position,
                                        dragTiltDegrees = baseTilt
                                    )
                                )
                                change.consume()
                            }
                        } else if (peeling) {
                            val dxDp = dx / max(1f, densityScale)
                            val dynamicTilt = (dxDp * 0.08f - 5f).coerceIn(-16f, 14f)
                            onPeelMove(
                                ActiveStickerPeelDrag(
                                    payload = payload,
                                    rootLocationPx = latestOrigin + change.position,
                                    dragTiltDegrees = dynamicTilt
                                )
                            )
                            change.consume()
                        }
                    }

                    if (peeling) {
                        onPeelEnd(payload, latestOrigin + lastLocalPos)
                    } else if (!lockedAsScroll && !wasConsumedExternally) {
                        val totalMove = (lastLocalPos - down.position).getDistance()
                        if (totalMove <= tapSlopPx) {
                            onTapPlace(payload)
                        }
                    }
                }
            }
    ) {
        QuickPeelArtwork(
            payload = payload,
            sizeDp = 42.dp,
            modifier = Modifier.graphicsLayer {
                alpha = if (isBeingPeeled) 0.22f else 1f
                val s = if (isBeingPeeled) 0.88f else 1f
                scaleX = s
                scaleY = s
            }
        )

        if (payload is QuickPeelPayload.Catalog && payload.isLocked) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(4.dp)
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(colors.lavender)
                    .border(1.dp, colors.stickerWhite, CircleShape)
            )
        }
    }
}

@Composable
internal fun QuickPeelArtwork(
    payload: QuickPeelPayload,
    sizeDp: Dp,
    modifier: Modifier = Modifier
) {
    when (payload) {
        is QuickPeelPayload.Catalog -> {
            val key = payload.item.itemKey
            if (key == "tape_sage_grid" || key == "tape_sage") {
                WashiTapeStrip(
                    style = WashiTapeStyle.SAGE_GRID,
                    width = sizeDp * 1.08f,
                    height = sizeDp * 0.44f,
                    rotationDegrees = -4f,
                    modifier = modifier
                )
            } else {
                StickerArtwork(
                    assetKey = key,
                    remoteUrl = payload.item.resolvedRemoteUrl,
                    size = sizeDp,
                    modifier = modifier
                )
            }
        }
        is QuickPeelPayload.Custom -> {
            StickerArtwork(
                assetKey = payload.entry.uri,
                size = sizeDp,
                modifier = modifier
            )
        }
    }
}

@Composable
internal fun LiftedStickerPeelOverlay(
    drag: ActiveStickerPeelDrag,
    containerOriginInRoot: Offset,
    quietMode: Boolean
) {
    val density = LocalDensity.current
    val previewSide = if (drag.payload.isWashiTape) 104.dp else 84.dp
    val sidePx = with(density) { previewSide.toPx() }
    val liftOffsetPx = with(density) { 20.dp.toPx() }
    val localCenterX = drag.rootLocationPx.x - containerOriginInRoot.x
    val localCenterY = drag.rootLocationPx.y - liftOffsetPx - containerOriginInRoot.y
    val offsetXDp = with(density) { (localCenterX - sidePx * 0.5f).toDp() }
    val offsetYDp = with(density) { (localCenterY - sidePx * 0.5f).toDp() }
    val scale = if (quietMode) 1.04f else 1.14f

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .offset(x = offsetXDp, y = offsetYDp)
            .size(previewSide)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                rotationZ = drag.dragTiltDegrees
            }
    ) {
        QuickPeelArtwork(payload = drag.payload, sizeDp = previewSide)
    }
}

@Composable
internal fun PencilPouchToolbar(
    isTrayExpanded: Boolean,
    isPlacingText: Boolean,
    hasActiveTextBox: Boolean,
    isListening: Boolean,
    isAmbientPlaying: Boolean,
    canUndo: Boolean,
    canRedo: Boolean,
    isAiAvailableOnDevice: Boolean,
    isAiNoteEnabled: Boolean,
    lang: String,
    onFontClicked: () -> Unit,
    onStickerTrayToggle: () -> Unit,
    onPhotoClicked: () -> Unit,
    onPaperClicked: () -> Unit,
    onPromptClicked: () -> Unit,
    onDictationClicked: () -> Unit,
    onAddTextClicked: () -> Unit,
    onUndoClicked: () -> Unit,
    onRedoClicked: () -> Unit,
    onOpenShareCard: () -> Unit,
    onOpenExport: () -> Unit,
    onOpenTemplates: () -> Unit,
    onOpenCombos: () -> Unit,
    onToggleChecklist: () -> Unit,
    onOpenAddNoteDialog: () -> Unit,
    onOpenLayers: () -> Unit,
    onOpenSounds: () -> Unit,
    onToggleAiNote: (Boolean) -> Unit,
    onConfirmDelete: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current
    val pouchBitmap = remember(context) { AssetBitmapCache.load(context, "obj_pencil_pouch") }
    val pouchLabel = L10n.text("editor.pouch.label", lang)

    val darkColorFilter = remember(colors.isDark) {
        if (!colors.isDark) {
            null
        } else {
            val matrix = ColorMatrix(
                floatArrayOf(
                    0.74f, 0f, 0f, 0f, -12f,
                    0f, 0.68f, 0f, 0f, -12f,
                    0f, 0f, 0.60f, 0f, -12f,
                    0f, 0f, 0f, 1f, 0f
                )
            )
            ColorFilter.colorMatrix(matrix)
        }
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = 6.dp, vertical = 2.dp)
            .height(162.dp)
            .semantics { contentDescription = pouchLabel }
    ) {
        if (pouchBitmap != null) {
            Image(
                bitmap = pouchBitmap,
                contentDescription = null,
                contentScale = ContentScale.FillBounds,
                colorFilter = darkColorFilter,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            val fallbackShape = RoundedCornerShape(20.dp)
            val fill = if (colors.isDark) Color(0xFF40362E) else PouchLightPaper
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .shadow(8.dp, fallbackShape)
                    .clip(fallbackShape)
                    .background(fill)
                    .border(1.2.dp, PouchStitchTan, fallbackShape)
            )
        }

        Column(
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxSize()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 16.dp, end = 16.dp, top = 15.dp)
            ) {
                PouchToolSlot(
                    assetKey = UIStickerAsset.TOOL_FONT.key,
                    label = L10n.text("editor.font", lang),
                    tiltDegrees = -7f,
                    onClick = onFontClicked,
                    modifier = Modifier.weight(1f)
                )
                PouchToolSlot(
                    assetKey = UIStickerAsset.TOOL_STICKER.key,
                    label = L10n.text("editor.stickers", lang),
                    tiltDegrees = if (isTrayExpanded) 0f else 5f,
                    selected = isTrayExpanded && !isPlacingText && !hasActiveTextBox,
                    onClick = onStickerTrayToggle,
                    modifier = Modifier.weight(1f)
                )
                PouchToolSlot(
                    assetKey = UIStickerAsset.TOOL_PHOTO.key,
                    label = L10n.text("editor.photo", lang),
                    tiltDegrees = -4f,
                    onClick = onPhotoClicked,
                    modifier = Modifier.weight(1f)
                )
                PouchToolSlot(
                    assetKey = UIStickerAsset.TOOL_PAPER.key,
                    label = L10n.text("editor.paper", lang),
                    tiltDegrees = 7f,
                    onClick = onPaperClicked,
                    modifier = Modifier.weight(1f)
                )
                PouchToolSlot(
                    assetKey = UIStickerAsset.TOOL_PROMPT.key,
                    label = L10n.text("editor.prompt", lang),
                    tiltDegrees = -5f,
                    onClick = onPromptClicked,
                    modifier = Modifier.weight(1f)
                )
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                    modifier = Modifier
                        .weight(1f)
                        .defaultMinSize(minHeight = 56.dp)
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        if (isListening) {
                            Box(
                                modifier = Modifier
                                    .size(40.dp)
                                    .clip(CircleShape)
                                    .background(colors.coral.copy(alpha = 0.32f))
                                    .border(1.5.dp, colors.coral.copy(alpha = 0.75f), CircleShape)
                            )
                        }
                        StickerButton(
                            assetKey = "stk_ui_mic_retro",
                            contentDescriptionText = L10n.text("editor.dictation", lang),
                            iconSize = 37.dp,
                            tiltDegrees = 5f,
                            selected = isListening,
                            onClick = onDictationClicked
                        )
                    }
                    PouchToolCaption(
                        text = L10n.text("editor.dictationShort", lang),
                        highlighted = isListening
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 22.dp, end = 22.dp, bottom = 10.dp)
            ) {
                PouchMoreMenuButton(
                    isAmbientPlaying = isAmbientPlaying,
                    isAiAvailableOnDevice = isAiAvailableOnDevice,
                    isAiNoteEnabled = isAiNoteEnabled,
                    lang = lang,
                    onOpenShareCard = onOpenShareCard,
                    onOpenExport = onOpenExport,
                    onOpenTemplates = onOpenTemplates,
                    onOpenCombos = onOpenCombos,
                    onToggleChecklist = onToggleChecklist,
                    onStartPlaceText = onAddTextClicked,
                    onOpenAddNoteDialog = onOpenAddNoteDialog,
                    onOpenLayers = onOpenLayers,
                    onOpenSounds = onOpenSounds,
                    onToggleAiNote = onToggleAiNote,
                    onConfirmDelete = onConfirmDelete
                )

                PouchAddTextPill(
                    isPlacingText = isPlacingText,
                    isDark = colors.isDark,
                    lang = lang,
                    onClick = onAddTextClicked
                )

                Spacer(modifier = Modifier.weight(1f))

                WoodenPouchActionButton(
                    assetKey = "stk_ui_undo_wood",
                    label = L10n.text("editor.undo", lang),
                    enabled = canUndo,
                    onClick = onUndoClicked
                )

                WoodenPouchActionButton(
                    assetKey = "stk_ui_redo_wood",
                    label = L10n.text("editor.redo", lang),
                    enabled = canRedo,
                    onClick = onRedoClicked
                )
            }
        }
    }
}

@Composable
private fun PouchToolSlot(
    assetKey: String,
    label: String,
    tiltDegrees: Float,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    selected: Boolean = false
) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
        modifier = modifier
            .defaultMinSize(minHeight = 56.dp)
            .clickable(onClick = onClick)
    ) {
        StickerButton(
            assetKey = assetKey,
            contentDescriptionText = label,
            iconSize = 37.dp,
            tiltDegrees = tiltDegrees,
            selected = selected,
            onClick = onClick
        )
        PouchToolCaption(text = label, highlighted = selected)
    }
}

@Composable
private fun PouchToolCaption(
    text: String,
    highlighted: Boolean = false
) {
    val colors = Palette.current
    val fill = when {
        highlighted -> colors.lavender
        colors.isDark -> PouchWalnutDarkFill.copy(alpha = 0.88f)
        else -> PouchLightPaper.copy(alpha = 0.88f)
    }
    val ink = when {
        highlighted -> colors.stickerWhite
        colors.isDark -> PouchWalnutDarkInk
        else -> PouchDarkInk
    }
    val stroke = when {
        highlighted -> colors.lavender
        colors.isDark -> PouchWalnutDarkStitch.copy(alpha = 0.45f)
        else -> PouchStitchTan.copy(alpha = 0.45f)
    }
    Text(
        text = text,
        style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.Bold),
        color = ink,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier
            .clip(CircleShape)
            .background(fill)
            .border(0.7.dp, stroke, CircleShape)
            .padding(horizontal = 5.dp, vertical = 1.dp)
    )
}

@Composable
private fun PouchAddTextPill(
    isPlacingText: Boolean,
    isDark: Boolean,
    lang: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val pillFill = when {
        isPlacingText -> colors.lavender
        isDark -> PouchWalnutDarkFill
        else -> PouchLightPaper
    }
    val inkColor = when {
        isPlacingText -> colors.stickerWhite
        isDark -> PouchWalnutDarkInk
        else -> PouchDarkInk
    }
    val stitchStroke = when {
        isPlacingText -> colors.stickerWhite.copy(alpha = 0.72f)
        isDark -> PouchWalnutDarkStitch.copy(alpha = 0.78f)
        else -> PouchStitchTan.copy(alpha = 0.88f)
    }
    val outerStroke = if (isDark) Color.Black.copy(alpha = 0.45f) else PouchDarkInk.copy(alpha = 0.24f)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .defaultMinSize(minHeight = 44.dp)
            .clickable(onClick = onClick)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .defaultMinSize(minHeight = 36.dp)
                .shadow(2.5.dp, CircleShape)
                .clip(CircleShape)
                .background(pillFill)
                .border(0.9.dp, outerStroke, CircleShape)
        ) {
            Canvas(modifier = Modifier.matchParentSize()) {
                val inset = 2.5.dp.toPx()
                val r = (size.height - inset * 2f) * 0.5f
                drawRoundRect(
                    color = stitchStroke,
                    topLeft = Offset(inset, inset),
                    size = androidx.compose.ui.geometry.Size(
                        max(1f, size.width - inset * 2f),
                        max(1f, size.height - inset * 2f)
                    ),
                    cornerRadius = CornerRadius(r, r),
                    style = Stroke(
                        width = 1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.5.dp.toPx(), 2.5.dp.toPx()))
                    )
                )
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                modifier = Modifier.padding(start = 9.dp, end = 13.dp, top = 4.dp, bottom = 4.dp)
            ) {
                StickerImageView(
                    asset = UIStickerAsset.TOOL_FONT,
                    size = 21.dp,
                    modifier = Modifier.graphicsLayer { rotationZ = -10f }
                )
                Text(
                    text = L10n.text("editor.textBox.add", lang),
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = inkColor,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun WoodenPouchActionButton(
    assetKey: String,
    label: String,
    enabled: Boolean,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(44.dp)
            .alpha(if (enabled) 1f else 0.42f)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable(enabled = enabled) {
                PeelHaptics.soft(context, 0.55f)
                onClick()
            }
    ) {
        StickerArtwork(assetKey = assetKey, size = 38.dp)
    }
}

@Composable
private fun PouchMoreMenuButton(
    isAmbientPlaying: Boolean,
    isAiAvailableOnDevice: Boolean,
    isAiNoteEnabled: Boolean,
    lang: String,
    onOpenShareCard: () -> Unit,
    onOpenExport: () -> Unit,
    onOpenTemplates: () -> Unit,
    onOpenCombos: () -> Unit,
    onToggleChecklist: () -> Unit,
    onStartPlaceText: () -> Unit,
    onOpenAddNoteDialog: () -> Unit,
    onOpenLayers: () -> Unit,
    onOpenSounds: () -> Unit,
    onToggleAiNote: (Boolean) -> Unit,
    onConfirmDelete: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var menuExpanded by remember { mutableStateOf(false) }
    val moreLabel = L10n.text("editor.more", lang)
    val rawSoundTitle = L10n.text("editor.sound.title", lang)
    val soundMenuLabel = if (rawSoundTitle.length > 18) {
        L10n.text("editor.sound.ambient", lang)
    } else {
        rawSoundTitle
    }

    Box {
        FourHoleWoodenButtonArt(
            isDark = colors.isDark,
            showActiveDot = isAmbientPlaying,
            dotColor = colors.waxSage,
            label = moreLabel,
            onClick = {
                PeelHaptics.selection(context)
                menuExpanded = true
            }
        )

        DropdownMenu(
            expanded = menuExpanded,
            onDismissRequest = { menuExpanded = false },
            containerColor = colors.paperCream
        ) {
            DropdownMenuItem(
                text = { Text(L10n.text("editor.more.shareCard", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenShareCard()
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("editor.more.export", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenExport()
                }
            )
            HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.35f))
            DropdownMenuItem(
                text = { Text(L10n.text("editor.templates", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenTemplates()
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("editor.combos.title", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenCombos()
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("editor.checklist", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onToggleChecklist()
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("editor.textBox.add", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onStartPlaceText()
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("editor.addNote", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenAddNoteDialog()
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("editor.layers", lang), color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenLayers()
                }
            )
            DropdownMenuItem(
                text = { Text(soundMenuLabel, color = colors.ink) },
                onClick = {
                    menuExpanded = false
                    onOpenSounds()
                }
            )
            if (isAiAvailableOnDevice) {
                DropdownMenuItem(
                    text = { Text(L10n.text("editor.ai.toggle", lang), color = colors.ink) },
                    trailingIcon = {
                        if (isAiNoteEnabled) {
                            Icon(
                                imageVector = Icons.Default.Check,
                                contentDescription = null,
                                tint = colors.waxSage,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    },
                    onClick = {
                        menuExpanded = false
                        onToggleAiNote(!isAiNoteEnabled)
                    }
                )
            }
            HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.35f))
            DropdownMenuItem(
                text = { Text(L10n.text("editor.delete", lang), color = colors.coral) },
                onClick = {
                    menuExpanded = false
                    onConfirmDelete()
                }
            )
        }
    }
}

@Composable
private fun FourHoleWoodenButtonArt(
    isDark: Boolean,
    showActiveDot: Boolean,
    dotColor: Color,
    label: String,
    onClick: () -> Unit
) {
    val woodTop = if (isDark) Color(0xFF735740) else Color(0xFFDEB582)
    val woodBottom = if (isDark) Color(0xFF4D3829) else Color(0xFFBF8F5E)
    val rimInk = if (isDark) Color(0xFF291C14) else Color(0xFF5E4029)
    val threadColor = if (isDark) PouchWalnutDarkInk else Color(0xFFFCF7EB)
    val dieCutBorder = if (isDark) Color(0xFFDBCCBA) else Color(0xFFFCFAF2)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(44.dp)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable(onClick = onClick)
    ) {
        Canvas(modifier = Modifier.size(38.dp)) {
            val cx = size.width * 0.5f
            val cy = size.height * 0.5f
            val c = Offset(cx, cy)
            drawCircle(color = dieCutBorder, radius = 19.dp.toPx(), center = c)
            drawCircle(
                brush = Brush.linearGradient(listOf(woodTop, woodBottom)),
                radius = 17.dp.toPx(),
                center = c
            )
            drawCircle(
                color = rimInk,
                radius = 17.dp.toPx(),
                center = c,
                style = Stroke(width = 1.3.dp.toPx())
            )
            drawCircle(
                color = rimInk.copy(alpha = 0.55f),
                radius = 13.4.dp.toPx(),
                center = c,
                style = Stroke(width = 0.9.dp.toPx())
            )

            val d = 4.2.dp.toPx()
            val h0 = Offset(cx - d, cy - d)
            val h1 = Offset(cx + d, cy - d)
            val h2 = Offset(cx - d, cy + d)
            val h3 = Offset(cx + d, cy + d)
            val holeR = 1.9.dp.toPx()
            drawCircle(color = rimInk.copy(alpha = 0.85f), radius = holeR, center = h0)
            drawCircle(color = rimInk.copy(alpha = 0.85f), radius = holeR, center = h1)
            drawCircle(color = rimInk.copy(alpha = 0.85f), radius = holeR, center = h2)
            drawCircle(color = rimInk.copy(alpha = 0.85f), radius = holeR, center = h3)

            drawLine(
                color = threadColor,
                start = h0,
                end = h3,
                strokeWidth = 1.85.dp.toPx(),
                cap = StrokeCap.Round
            )
            drawLine(
                color = threadColor,
                start = h1,
                end = h2,
                strokeWidth = 1.85.dp.toPx(),
                cap = StrokeCap.Round
            )
        }

        if (showActiveDot) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = 2.dp, end = 2.dp)
                    .size(9.dp)
                    .clip(CircleShape)
                    .background(dotColor)
                    .border(1.2.dp, dieCutBorder, CircleShape)
            )
        }
    }
}
