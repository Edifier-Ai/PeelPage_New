package com.peelpage.penguinjournal.feature.journal

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateRotation
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.FlipToFront
import androidx.compose.material.icons.filled.OpenInFull
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.RichTextSpanMark
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

internal data class EditorStageGeometry(
    val viewportBoundsInRoot: Rect = Rect.Zero,
    val stageOriginInRoot: Offset = Offset.Zero,
    val pageWidthPx: Float = 1f,
    val refPageHeightPx: Float = 1f
) {
    fun suggestedViewportY(bottomOverlayInsetPx: Float): Double {
        if (refPageHeightPx <= 1f || viewportBoundsInRoot.height <= 1f) return 0.36
        val visibleH = max(120f, viewportBoundsInRoot.height - bottomOverlayInsetPx)
        val scrollInStage = max(0f, viewportBoundsInRoot.top - stageOriginInRoot.y)
        val targetDocY = max(56f, scrollInStage + visibleH * 0.42f)
        return (targetDocY / refPageHeightPx).toDouble()
            .coerceIn(0.10, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
    }

    fun normalizedCanvasPoint(rootDropPoint: Offset, bottomOverlayInsetPx: Float): Pair<Double, Double>? {
        if (pageWidthPx <= 1f || refPageHeightPx <= 1f || viewportBoundsInRoot.width <= 1f) return null
        val maxVisibleBottom = max(viewportBoundsInRoot.top + 56f, viewportBoundsInRoot.bottom - bottomOverlayInsetPx)
        val insideX = rootDropPoint.x >= viewportBoundsInRoot.left - 20f &&
            rootDropPoint.x <= viewportBoundsInRoot.right + 20f
        val insideY = rootDropPoint.y >= viewportBoundsInRoot.top - 14f &&
            rootDropPoint.y <= maxVisibleBottom
        if (!insideX || !insideY) return null
        val localX = rootDropPoint.x - stageOriginInRoot.x
        val localY = rootDropPoint.y - stageOriginInRoot.y
        val normX = (localX / pageWidthPx).toDouble().coerceIn(0.12, 0.88)
        val normY = (localY / refPageHeightPx).toDouble()
            .coerceIn(0.08, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
        return normX to normY
    }
}

@Composable
internal fun EditorCanvasSection(
    title: String,
    onTitleChange: (String) -> Unit,
    onTitleFocusChanged: (Boolean) -> Unit,
    titleFocusRequester: FocusRequester,
    bodyValue: TextFieldValue,
    bodySpans: List<RichTextSpanMark>,
    onBodyValueChange: (TextFieldValue) -> Unit,
    onBodyFocusChanged: (Boolean) -> Unit,
    onToggleCheckboxLine: (Int) -> Unit,
    bodyFocusRequester: FocusRequester,
    fontId: String,
    fontSize: Double,
    lineSpacing: Double,
    canvas: CanvasDocument,
    attachmentsById: Map<String, JournalAttachmentEntity>,
    selectedPieceId: String?,
    editingTextBoxId: String?,
    bouncingPieceIds: Set<String>,
    isPlacingText: Boolean,
    isFormatBarVisible: Boolean,
    bottomOverlayInsetDp: Dp,
    scrollState: ScrollState,
    quietMode: Boolean,
    lang: String,
    onSelectPiece: (String?) -> Unit,
    onBeginEditTextBox: (String) -> Unit,
    onEndEditTextBox: (removeIfEmpty: Boolean, clearSelection: Boolean) -> Unit,
    onFreeTextCaptionChange: (id: String, text: String) -> Unit,
    onBeforeCanvasMutation: () -> Unit,
    onUpdatePieceLive: (CanvasItem) -> Unit,
    onCommitPieceTransform: (CanvasItem) -> Unit,
    onDeletePiece: (CanvasItem) -> Unit,
    onBringPieceToFront: (String) -> Unit,
    onPlaceTextBoxAt: (normX: Double, normY: Double) -> Unit,
    onStageGeometryChanged: (EditorStageGeometry) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val density = LocalDensity.current
    var activePieceGestures by remember { mutableIntStateOf(0) }
    var viewportBounds by remember { mutableStateOf(Rect.Zero) }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .onGloballyPositioned { coords ->
                viewportBounds = coords.boundsInRoot()
            }
    ) {
        val composerWidthDp = max(240f, maxWidth.value - 20f).dp
        val refPageHeightDp = (composerWidthDp.value * 1.38f).dp
        val pageWidthPx = with(density) { composerWidthDp.toPx() }
        val refPageHeightPx = with(density) { refPageHeightDp.toPx() }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(state = scrollState, enabled = activePieceGestures == 0)
        ) {
            EditorTitleField(
                title = title,
                isCompactVertical = isFormatBarVisible,
                lang = lang,
                focusRequester = titleFocusRequester,
                onTitleChange = onTitleChange,
                onFocusChanged = onTitleFocusChanged
            )

            HorizontalDivider(
                color = colors.stitchLine.copy(alpha = 0.35f),
                thickness = 0.8.dp,
                modifier = Modifier.padding(horizontal = 20.dp)
            )

            EditorCollageStage(
                composerWidthDp = composerWidthDp,
                refPageHeightDp = refPageHeightDp,
                pageWidthPx = pageWidthPx,
                refPageHeightPx = refPageHeightPx,
                viewportBounds = viewportBounds,
                bodyValue = bodyValue,
                bodySpans = bodySpans,
                onBodyValueChange = onBodyValueChange,
                onBodyFocusChanged = onBodyFocusChanged,
                onToggleCheckboxLine = onToggleCheckboxLine,
                bodyFocusRequester = bodyFocusRequester,
                fontId = fontId,
                fontSize = fontSize,
                lineSpacing = lineSpacing,
                canvas = canvas,
                attachmentsById = attachmentsById,
                selectedPieceId = selectedPieceId,
                editingTextBoxId = editingTextBoxId,
                bouncingPieceIds = bouncingPieceIds,
                isPlacingText = isPlacingText,
                bottomOverlayInsetDp = bottomOverlayInsetDp,
                quietMode = quietMode,
                lang = lang,
                onGestureActiveDelta = { delta ->
                    activePieceGestures = (activePieceGestures + delta).coerceAtLeast(0)
                },
                onSelectPiece = onSelectPiece,
                onBeginEditTextBox = onBeginEditTextBox,
                onEndEditTextBox = onEndEditTextBox,
                onFreeTextCaptionChange = onFreeTextCaptionChange,
                onBeforeCanvasMutation = onBeforeCanvasMutation,
                onUpdatePieceLive = onUpdatePieceLive,
                onCommitPieceTransform = onCommitPieceTransform,
                onDeletePiece = onDeletePiece,
                onBringPieceToFront = onBringPieceToFront,
                onPlaceTextBoxAt = onPlaceTextBoxAt,
                onStageGeometryChanged = onStageGeometryChanged
            )
        }
    }
}

@Composable
private fun EditorTitleField(
    title: String,
    isCompactVertical: Boolean,
    lang: String,
    focusRequester: FocusRequester,
    onTitleChange: (String) -> Unit,
    onFocusChanged: (Boolean) -> Unit
) {
    val colors = Palette.current
    val titleStyle = PeelTypography.pageTitle.copy(
        color = colors.ink,
        textAlign = TextAlign.Center
    )
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                start = 24.dp,
                end = 24.dp,
                top = if (isCompactVertical) 8.dp else 12.dp,
                bottom = if (isCompactVertical) 4.dp else 6.dp
            )
    ) {
        if (title.isEmpty()) {
            Text(
                text = L10n.text("editor.titleField", lang),
                style = titleStyle,
                color = colors.inkTertiary,
                textAlign = TextAlign.Center
            )
        }
        BasicTextField(
            value = title,
            onValueChange = onTitleChange,
            singleLine = true,
            textStyle = titleStyle,
            cursorBrush = SolidColor(colors.lavender),
            modifier = Modifier
                .fillMaxWidth()
                .focusRequester(focusRequester)
                .onFocusChanged { onFocusChanged(it.isFocused) }
        )
    }
}

@Composable
private fun EditorCollageStage(
    composerWidthDp: Dp,
    refPageHeightDp: Dp,
    pageWidthPx: Float,
    refPageHeightPx: Float,
    viewportBounds: Rect,
    bodyValue: TextFieldValue,
    bodySpans: List<RichTextSpanMark>,
    onBodyValueChange: (TextFieldValue) -> Unit,
    onBodyFocusChanged: (Boolean) -> Unit,
    onToggleCheckboxLine: (Int) -> Unit,
    bodyFocusRequester: FocusRequester,
    fontId: String,
    fontSize: Double,
    lineSpacing: Double,
    canvas: CanvasDocument,
    attachmentsById: Map<String, JournalAttachmentEntity>,
    selectedPieceId: String?,
    editingTextBoxId: String?,
    bouncingPieceIds: Set<String>,
    isPlacingText: Boolean,
    bottomOverlayInsetDp: Dp,
    quietMode: Boolean,
    lang: String,
    onGestureActiveDelta: (Int) -> Unit,
    onSelectPiece: (String?) -> Unit,
    onBeginEditTextBox: (String) -> Unit,
    onEndEditTextBox: (removeIfEmpty: Boolean, clearSelection: Boolean) -> Unit,
    onFreeTextCaptionChange: (id: String, text: String) -> Unit,
    onBeforeCanvasMutation: () -> Unit,
    onUpdatePieceLive: (CanvasItem) -> Unit,
    onCommitPieceTransform: (CanvasItem) -> Unit,
    onDeletePiece: (CanvasItem) -> Unit,
    onBringPieceToFront: (String) -> Unit,
    onPlaceTextBoxAt: (normX: Double, normY: Double) -> Unit,
    onStageGeometryChanged: (EditorStageGeometry) -> Unit
) {
    val colors = Palette.current
    val density = LocalDensity.current
    var measuredBodyHeightPx by remember { mutableIntStateOf(0) }
    var textLayoutResult by remember { mutableStateOf<TextLayoutResult?>(null) }

    val sortedItems = remember(canvas.items) { canvas.items.sortedBy { it.zIndex } }
    val bodyHeightVal = with(density) { measuredBodyHeightPx.toDp().value }
    val lowestCollageVal = remember(sortedItems, composerWidthDp, refPageHeightDp, fontSize) {
        estimateLowestCollageBottomDp(
            items = sortedItems,
            composerWidthVal = composerWidthDp.value,
            refPageHeightVal = refPageHeightDp.value,
            defaultFontSize = fontSize,
            scaleRatio = 1f
        )
    }
    val requiredContentVal = max(
        bodyHeightVal + 40f,
        if (lowestCollageVal > 0f) lowestCollageVal + 72f else 0f
    )
    val stageHeightDp = max(
        refPageHeightDp.value,
        requiredContentVal + bottomOverlayInsetDp.value
    ).dp

    Box(
        modifier = Modifier
            .width(composerWidthDp)
            .height(stageHeightDp)
            .onGloballyPositioned { coords ->
                onStageGeometryChanged(
                    EditorStageGeometry(
                        viewportBoundsInRoot = viewportBounds,
                        stageOriginInRoot = coords.positionInRoot(),
                        pageWidthPx = pageWidthPx,
                        refPageHeightPx = refPageHeightPx
                    )
                )
            }
    ) {
        if (selectedPieceId != null || editingTextBoxId != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(selectedPieceId, editingTextBoxId) {
                        detectTapGestures {
                            if (editingTextBoxId != null) {
                                onEndEditTextBox(true, true)
                            } else {
                                onSelectPiece(null)
                            }
                        }
                    }
            )
        }

        EditorRichBodyField(
            bodyValue = bodyValue,
            bodySpans = bodySpans,
            hasCanvasTextItems = sortedItems.any { it.isFreeTextPiece() },
            isPlacingText = isPlacingText,
            fontId = fontId,
            fontSize = fontSize,
            lineSpacing = lineSpacing,
            bottomOverlayInsetDp = bottomOverlayInsetDp,
            lang = lang,
            focusRequester = bodyFocusRequester,
            textLayoutResult = textLayoutResult,
            onTextLayout = { textLayoutResult = it },
            onMeasuredHeightPx = { measuredBodyHeightPx = it },
            onBodyValueChange = onBodyValueChange,
            onBodyFocusChanged = onBodyFocusChanged,
            onToggleCheckboxLine = onToggleCheckboxLine
        )

        for (item in sortedItems) {
            key(item.id) {
                InteractiveCanvasPiece(
                    item = item,
                    attachment = item.attachmentId?.let { attachmentsById[it] },
                    defaultFontId = fontId,
                    defaultFontSize = fontSize,
                    composerWidthVal = composerWidthDp.value,
                    refPageHeightVal = refPageHeightDp.value,
                    pageWidthPx = pageWidthPx,
                    refPageHeightPx = refPageHeightPx,
                    isSelected = selectedPieceId == item.id,
                    isEditingText = editingTextBoxId == item.id,
                    isBouncing = bouncingPieceIds.contains(item.id),
                    isPlacingText = isPlacingText,
                    quietMode = quietMode,
                    lang = lang,
                    colors = colors,
                    onGestureActiveDelta = onGestureActiveDelta,
                    onSelectPiece = onSelectPiece,
                    onBeginEditTextBox = onBeginEditTextBox,
                    onEndEditTextBox = onEndEditTextBox,
                    onFreeTextCaptionChange = onFreeTextCaptionChange,
                    onBeforeCanvasMutation = onBeforeCanvasMutation,
                    onUpdatePieceLive = onUpdatePieceLive,
                    onCommitPieceTransform = onCommitPieceTransform
                )
            }
        }

        val activeGizmoItem = if (!isPlacingText && editingTextBoxId == null && selectedPieceId != null) {
            sortedItems.firstOrNull { it.id == selectedPieceId }
        } else {
            null
        }
        if (activeGizmoItem != null) {
            PieceSelectionGizmoOverlay(
                item = activeGizmoItem,
                defaultFontSize = fontSize,
                composerWidthVal = composerWidthDp.value,
                refPageHeightVal = refPageHeightDp.value,
                pageWidthPx = pageWidthPx,
                lang = lang,
                onGestureActiveDelta = onGestureActiveDelta,
                onBeforeCanvasMutation = onBeforeCanvasMutation,
                onUpdatePieceLive = onUpdatePieceLive,
                onCommitPieceTransform = onCommitPieceTransform,
                onDeletePiece = { onDeletePiece(activeGizmoItem) },
                onBringToFront = { onBringPieceToFront(activeGizmoItem.id) },
                onEditTextBox = { onBeginEditTextBox(activeGizmoItem.id) }
            )
        }

        if (isPlacingText) {
            TextPlacementStageOverlay(
                pageWidthPx = pageWidthPx,
                refPageHeightPx = refPageHeightPx,
                lavenderColor = colors.lavender,
                onPlaceTextBoxAt = onPlaceTextBoxAt
            )
        }
    }
}

@Composable
private fun EditorRichBodyField(
    bodyValue: TextFieldValue,
    bodySpans: List<RichTextSpanMark>,
    hasCanvasTextItems: Boolean,
    isPlacingText: Boolean,
    fontId: String,
    fontSize: Double,
    lineSpacing: Double,
    bottomOverlayInsetDp: Dp,
    lang: String,
    focusRequester: FocusRequester,
    textLayoutResult: TextLayoutResult?,
    onTextLayout: (TextLayoutResult) -> Unit,
    onMeasuredHeightPx: (Int) -> Unit,
    onBodyValueChange: (TextFieldValue) -> Unit,
    onBodyFocusChanged: (Boolean) -> Unit,
    onToggleCheckboxLine: (Int) -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val bodyStyle = PeelTypography.journalFont(
        fontId = fontId,
        sizeSp = fontSize.toFloat(),
        lineSpacingSp = lineSpacing.toFloat()
    ).copy(color = colors.ink)
    val visualTransformation = remember(bodySpans, colors) {
        RichBodyVisualTransformation(bodySpans, colors)
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                start = 14.dp,
                end = 14.dp,
                top = 10.dp,
                bottom = bottomOverlayInsetDp
            )
            .onSizeChanged { onMeasuredHeightPx(it.height) }
    ) {
        if (bodyValue.text.isEmpty() && !hasCanvasTextItems) {
            Text(
                text = L10n.text("editor.placeholder", lang),
                style = bodyStyle,
                color = colors.inkTertiary
            )
        }

        BasicTextField(
            value = bodyValue,
            onValueChange = onBodyValueChange,
            enabled = !isPlacingText,
            textStyle = bodyStyle,
            visualTransformation = visualTransformation,
            cursorBrush = SolidColor(colors.lavender),
            onTextLayout = onTextLayout,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 160.dp)
                .focusRequester(focusRequester)
                .onFocusChanged { onBodyFocusChanged(it.isFocused) }
        )

        val layout = textLayoutResult
        if (layout != null && !isPlacingText && bodyValue.text.isNotEmpty()) {
            ChecklistHitboxes(
                rawText = bodyValue.text,
                layout = layout,
                density = density,
                onToggleLine = { lineStart ->
                    PeelHaptics.selection(context)
                    onToggleCheckboxLine(lineStart)
                }
            )
        }
    }
}

@Composable
private fun ChecklistHitboxes(
    rawText: String,
    layout: TextLayoutResult,
    density: Density,
    onToggleLine: (Int) -> Unit
) {
    val lineStarts = remember(rawText) {
        val list = ArrayList<Int>()
        var cursor = 0
        while (cursor < rawText.length) {
            val isCheckbox = rawText.startsWith(EditorRichTextHelper.UNCHECKED_PREFIX, cursor) ||
                rawText.startsWith(EditorRichTextHelper.CHECKED_PREFIX, cursor)
            if (isCheckbox) {
                list += cursor
            }
            val nextNl = rawText.indexOf('\n', cursor)
            if (nextNl == -1) break
            cursor = nextNl + 1
        }
        list
    }

    for (lineStart in lineStarts) {
        if (lineStart > layout.layoutInput.text.length) continue
        val visualLine = runCatching { layout.getLineForOffset(lineStart) }.getOrNull() ?: continue
        val topPx = layout.getLineTop(visualLine)
        val bottomPx = layout.getLineBottom(visualLine)
        val yDp = with(density) { max(0f, topPx - 6f).toDp() }
        val hDp = with(density) { max(36.dp.toPx(), bottomPx - topPx + 12f).toDp() }

        Box(
            modifier = Modifier
                .offset(x = (-6).dp, y = yDp)
                .size(width = 40.dp, height = hDp)
                .clickable(
                    interactionSource = remember(lineStart) { MutableInteractionSource() },
                    indication = null,
                    onClick = { onToggleLine(lineStart) }
                )
        )
    }
}

@Composable
private fun InteractiveCanvasPiece(
    item: CanvasItem,
    attachment: JournalAttachmentEntity?,
    defaultFontId: String,
    defaultFontSize: Double,
    composerWidthVal: Float,
    refPageHeightVal: Float,
    pageWidthPx: Float,
    refPageHeightPx: Float,
    isSelected: Boolean,
    isEditingText: Boolean,
    isBouncing: Boolean,
    isPlacingText: Boolean,
    quietMode: Boolean,
    lang: String,
    colors: PeelColors,
    onGestureActiveDelta: (Int) -> Unit,
    onSelectPiece: (String?) -> Unit,
    onBeginEditTextBox: (String) -> Unit,
    onEndEditTextBox: (removeIfEmpty: Boolean, clearSelection: Boolean) -> Unit,
    onFreeTextCaptionChange: (id: String, text: String) -> Unit,
    onBeforeCanvasMutation: () -> Unit,
    onUpdatePieceLive: (CanvasItem) -> Unit,
    onCommitPieceTransform: (CanvasItem) -> Unit
) {
    val context = LocalContext.current
    val itemWidthVal = max(36f, composerWidthVal * item.widthRatio.toFloat())
    val itemHeightVal = estimateRenderedItemHeightVal(item, itemWidthVal, defaultFontSize, 1f)
    val centerXVal = composerWidthVal * item.x.toFloat()
    val centerYVal = refPageHeightVal * item.y.toFloat()
    val topLeftX = (centerXVal - itemWidthVal * 0.5f).dp
    val topLeftY = (centerYVal - itemHeightVal * 0.5f).dp

    var isLifted by remember { mutableStateOf(false) }
    val targetScale = when {
        isBouncing -> 1.18f
        isLifted -> 1.05f
        else -> 1.0f
    }
    val animatedScale by animateFloatAsState(
        targetValue = targetScale,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quietMode),
        label = "pieceScale"
    )

    val latestItem by rememberUpdatedState(item)
    val latestSelected by rememberUpdatedState(isSelected)

    Box(
        modifier = Modifier
            .offset(x = topLeftX, y = topLeftY)
            .width(itemWidthVal.dp)
            .then(
                if (!isPlacingText && !isEditingText) {
                    Modifier.pointerInput(item.id, pageWidthPx, refPageHeightPx) {
                        detectPieceTapAndTransform(
                            pageWidthPx = pageWidthPx,
                            refPageHeightPx = refPageHeightPx,
                            readCurrentItem = { latestItem },
                            onTap = {
                                PeelHaptics.selection(context)
                                val cur = latestItem
                                if (latestSelected && cur.isFreeTextPiece()) {
                                    onBeginEditTextBox(cur.id)
                                } else {
                                    onSelectPiece(cur.id)
                                }
                            },
                            onTransformStart = {
                                onSelectPiece(latestItem.id)
                                onBeforeCanvasMutation()
                                onGestureActiveDelta(1)
                                isLifted = true
                                PeelHaptics.soft(context, 0.45f)
                                SoundPlayer.play(EditorSFX.STICKER_PEEL)
                            },
                            onZeroSnap = { PeelHaptics.ratchetTick(context) },
                            onTransformUpdate = onUpdatePieceLive,
                            onTransformEnd = { finalItem ->
                                isLifted = false
                                onGestureActiveDelta(-1)
                                PeelHaptics.soft(context, 0.65f)
                                onCommitPieceTransform(finalItem)
                            }
                        )
                    }
                } else {
                    Modifier
                }
            )
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .alpha(if (item.isPreviewLocked == true) 0.72f else 1f)
                .graphicsLayer {
                    rotationZ = item.rotationDeg.toFloat()
                    scaleX = animatedScale
                    scaleY = animatedScale
                }
        ) {
            when {
                isEditingText && item.isFreeTextPiece() -> {
                    EditableFreeTextPiece(
                        item = item,
                        defaultFontId = defaultFontId,
                        defaultFontSize = defaultFontSize,
                        widthVal = itemWidthVal,
                        minHeightVal = itemHeightVal,
                        lang = lang,
                        colors = colors,
                        onTextChange = { next -> onFreeTextCaptionChange(item.id, next) },
                        onBlur = { onEndEditTextBox(true, true) }
                    )
                }
                attachment != null || item.type == "polaroid_photo" -> {
                    RenderedPolaroidPiece(
                        item = item,
                        attachment = attachment,
                        widthVal = itemWidthVal,
                        scaleRatio = 1f,
                        blurText = false,
                        colors = colors
                    )
                }
                item.isFreeTextPiece() -> {
                    RenderedFreeTextPiece(
                        item = item,
                        defaultFontId = defaultFontId,
                        defaultFontSize = defaultFontSize,
                        widthVal = itemWidthVal,
                        minHeightVal = itemHeightVal,
                        scaleRatio = 1f,
                        blurText = false,
                        colors = colors
                    )
                }
                item.type == "washi_tape" || item.stickerId?.startsWith("tape_") == true -> {
                    val h = max(16f, itemWidthVal * 0.28f).dp
                    val tapeStyle = if (item.stickerId?.contains("lavender") == true) {
                        WashiTapeStyle.LAVENDER
                    } else {
                        WashiTapeStyle.SAGE_GRID
                    }
                    WashiTapeStrip(
                        style = tapeStyle,
                        width = itemWidthVal.dp,
                        height = h
                    )
                }
                else -> {
                    val customUri = item.stickerImageURL?.takeIf { it.startsWith("local-custom://") }
                    val key = customUri ?: item.stickerId.orEmpty()
                    if (key.isNotEmpty()) {
                        StickerArtwork(
                            assetKey = key,
                            remoteUrl = if (customUri == null) item.stickerImageURL else null,
                            size = itemWidthVal.dp
                        )
                    }
                }
            }
        }
    }
}

private suspend fun PointerInputScope.detectPieceTapAndTransform(
    pageWidthPx: Float,
    refPageHeightPx: Float,
    readCurrentItem: () -> CanvasItem,
    onTap: () -> Unit,
    onTransformStart: () -> Unit,
    onZeroSnap: () -> Unit,
    onTransformUpdate: (CanvasItem) -> Unit,
    onTransformEnd: (CanvasItem) -> Unit
) {
    awaitEachGesture {
        awaitFirstDown(requireUnconsumed = false)
        val slop = viewConfiguration.touchSlop
        var started = false
        var totalPan = Offset.Zero
        var totalZoom = 1f
        var totalRot = 0f
        var workingItem = readCurrentItem()

        try {
            do {
                val event = awaitPointerEvent()
                val canceled = event.changes.any { it.isConsumed }
                if (canceled && !started) break

                val zoomChange = event.calculateZoom()
                val rotChange = event.calculateRotation()
                val panChange = event.calculatePan()

                if (!started) {
                    totalPan += panChange
                    totalZoom *= zoomChange
                    totalRot += rotChange
                    val panDist = totalPan.getDistance()
                    val zoomDist = abs(1f - totalZoom) * 120f
                    val rotDist = abs(totalRot) * 2f
                    if (panDist > slop || zoomDist > slop || rotDist > slop) {
                        started = true
                        workingItem = readCurrentItem()
                        onTransformStart()
                    }
                }

                if (started) {
                    workingItem = applyPieceGestureDelta(
                        current = workingItem,
                        panPx = panChange,
                        zoom = zoomChange,
                        rotationDeltaDeg = rotChange.toDouble(),
                        pageWidthPx = pageWidthPx,
                        refPageHeightPx = refPageHeightPx,
                        onZeroSnap = onZeroSnap
                    )
                    onTransformUpdate(workingItem)
                    consumeChangedPointers(event.changes)
                }
            } while (event.changes.any { it.pressed })

            if (!started) {
                onTap()
            }
        } finally {
            if (started) {
                onTransformEnd(workingItem)
            }
        }
    }
}

private fun consumeChangedPointers(changes: List<androidx.compose.ui.input.pointer.PointerInputChange>) {
    for (change in changes) {
        if (change.positionChanged()) {
            change.consume()
        }
    }
}

private fun applyPieceGestureDelta(
    current: CanvasItem,
    panPx: Offset,
    zoom: Float,
    rotationDeltaDeg: Double,
    pageWidthPx: Float,
    refPageHeightPx: Float,
    onZeroSnap: () -> Unit
): CanvasItem {
    val safeW = max(1f, pageWidthPx)
    val safeRefH = max(1f, refPageHeightPx)
    val nextX = (current.x + (panPx.x / safeW).toDouble()).coerceIn(0.04, 0.96)
    val nextY = (current.y + (panPx.y / safeRefH).toDouble())
        .coerceIn(0.04, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)

    val minRatio = if (current.isFreeTextPiece()) 0.16 else 0.12
    val maxRatio = if (current.isFreeTextPiece()) 0.92 else 0.84
    val nextWidthRatio = (current.widthRatio * zoom.toDouble()).coerceIn(minRatio, maxRatio)

    var nextDeg = current.rotationDeg + rotationDeltaDeg
    if (abs(rotationDeltaDeg) > 0.01 && abs(nextDeg) < 2.5) {
        if (abs(current.rotationDeg) >= 2.5) {
            onZeroSnap()
        }
        nextDeg = 0.0
    }

    return current.copy(
        x = nextX,
        y = nextY,
        widthRatio = nextWidthRatio,
        rotationDeg = nextDeg
    )
}

@Composable
private fun EditableFreeTextPiece(
    item: CanvasItem,
    defaultFontId: String,
    defaultFontSize: Double,
    widthVal: Float,
    minHeightVal: Float,
    lang: String,
    colors: PeelColors,
    onTextChange: (String) -> Unit,
    onBlur: () -> Unit
) {
    val focusRequester = remember { FocusRequester() }
    var hadFocus by remember { mutableStateOf(false) }
    val initialText = remember(item.id) { item.caption.orEmpty() }
    var fieldValue by remember(item.id) {
        mutableStateOf(TextFieldValue(text = initialText, selection = TextRange(initialText.length)))
    }

    LaunchedEffect(item.caption) {
        val incoming = item.caption.orEmpty()
        if (incoming != fieldValue.text) {
            fieldValue = TextFieldValue(text = incoming, selection = TextRange(incoming.length))
        }
    }

    LaunchedEffect(item.id) {
        runCatching { focusRequester.requestFocus() }
    }

    val backdrop = FreeTextBackdropStyle.resolved(item)
    val inkColor = FreeTextInkToken.resolved(item).resolveColor(colors)
    val alignment = FreeTextAlignment.resolved(item)
    val fontSizeSp = max(10f, (item.fontSize ?: defaultFontSize).toFloat())
    val style = PeelTypography.journalFont(
        fontId = item.fontID ?: defaultFontId,
        sizeSp = fontSizeSp,
        lineSpacingSp = 4f,
        isBold = item.isBold == true,
        isItalic = item.isItalic == true
    ).copy(color = inkColor, textAlign = alignment.textAlign)

    val padH = when (backdrop) {
        FreeTextBackdropStyle.PLAIN -> 8.dp
        FreeTextBackdropStyle.STICKY_BUTTER -> 11.dp
        else -> 12.dp
    }
    val padV = when (backdrop) {
        FreeTextBackdropStyle.PLAIN -> 6.dp
        FreeTextBackdropStyle.TAPE_LABEL -> 7.dp
        FreeTextBackdropStyle.PAPER_CARD -> 10.dp
        FreeTextBackdropStyle.STICKY_BUTTER -> 12.dp
    }
    val shape = when (backdrop) {
        FreeTextBackdropStyle.PLAIN -> RoundedCornerShape(8.dp)
        FreeTextBackdropStyle.PAPER_CARD -> RoundedCornerShape(10.dp)
        FreeTextBackdropStyle.TAPE_LABEL -> RoundedCornerShape(6.dp)
        FreeTextBackdropStyle.STICKY_BUTTER -> RoundedCornerShape(8.dp)
    }

    Box(modifier = Modifier.width(widthVal.dp)) {
        Box(
            contentAlignment = alignment.boxAlignment,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = minHeightVal.dp)
                .then(
                    when (backdrop) {
                        FreeTextBackdropStyle.PLAIN -> Modifier
                        FreeTextBackdropStyle.PAPER_CARD ->
                            Modifier
                                .shadow(3.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.16f))
                                .clip(shape)
                                .background(colors.paperCream.copy(alpha = 0.96f))
                                .border(0.9.dp, colors.stitchLine.copy(alpha = 0.62f), shape)
                        FreeTextBackdropStyle.TAPE_LABEL ->
                            Modifier
                                .shadow(2.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.10f))
                                .clip(shape)
                                .background(colors.sageSoft.copy(alpha = 0.86f))
                                .border(0.8.dp, colors.waxSage.copy(alpha = 0.35f), shape)
                        FreeTextBackdropStyle.STICKY_BUTTER ->
                            Modifier
                                .shadow(4.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.18f))
                                .clip(shape)
                                .background(colors.butterSoft)
                                .border(0.85.dp, colors.stitchLine.copy(alpha = 0.58f), shape)
                    }
                )
        ) {
            Canvas(modifier = Modifier.matchParentSize()) {
                drawRoundRect(
                    color = colors.lavender.copy(alpha = 0.85f),
                    cornerRadius = CornerRadius(10.dp.toPx(), 10.dp.toPx()),
                    style = Stroke(
                        width = 1.4.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }

            Box(
                contentAlignment = alignment.boxAlignment,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = padH, vertical = padV)
            ) {
                if (fieldValue.text.isEmpty()) {
                    Text(
                        text = L10n.text("editor.textBox.placeholder", lang),
                        style = style,
                        color = colors.inkTertiary,
                        textAlign = alignment.textAlign,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                BasicTextField(
                    value = fieldValue,
                    onValueChange = { next ->
                        fieldValue = next
                        onTextChange(next.text)
                    },
                    textStyle = style,
                    cursorBrush = SolidColor(colors.lavender),
                    modifier = Modifier
                        .fillMaxWidth()
                        .focusRequester(focusRequester)
                        .onFocusChanged { focusState ->
                            if (focusState.isFocused) {
                                hadFocus = true
                            } else if (hadFocus) {
                                onBlur()
                            }
                        }
                )
            }
        }

        if (backdrop == FreeTextBackdropStyle.STICKY_BUTTER) {
            WashiTapeStrip(
                style = WashiTapeStyle.LAVENDER,
                width = min(44f, widthVal * 0.36f).dp,
                height = 12.dp,
                rotationDegrees = 1.8f,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .offset(y = (-6).dp)
            )
        }
    }
}

@Composable
private fun PieceSelectionGizmoOverlay(
    item: CanvasItem,
    defaultFontSize: Double,
    composerWidthVal: Float,
    refPageHeightVal: Float,
    pageWidthPx: Float,
    lang: String,
    onGestureActiveDelta: (Int) -> Unit,
    onBeforeCanvasMutation: () -> Unit,
    onUpdatePieceLive: (CanvasItem) -> Unit,
    onCommitPieceTransform: (CanvasItem) -> Unit,
    onDeletePiece: () -> Unit,
    onBringToFront: () -> Unit,
    onEditTextBox: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val density = LocalDensity.current

    val pieceWidthVal = max(36f, composerWidthVal * item.widthRatio.toFloat())
    val pieceHeightVal = estimateRenderedItemHeightVal(item, pieceWidthVal, defaultFontSize, 1f)
    val frameWidthVal = max(52f, pieceWidthVal + 20f)
    val frameHeightVal = max(52f, pieceHeightVal + 20f)
    val centerXVal = composerWidthVal * item.x.toFloat()
    val centerYVal = refPageHeightVal * item.y.toFloat()

    val rad = item.rotationDeg * PI / 180.0
    val cosA = cos(rad).toFloat()
    val sinA = sin(rad).toFloat()
    val halfW = frameWidthVal * 0.5f
    val halfH = frameHeightVal * 0.5f

    fun cornerCenter(localX: Float, localY: Float): Pair<Float, Float> {
        val rx = localX * cosA - localY * sinA
        val ry = localX * sinA + localY * cosA
        return (centerXVal + rx) to (centerYVal + ry)
    }

    val topLeftCorner = cornerCenter(-halfW, -halfH)
    val topRightCorner = cornerCenter(halfW, -halfH)
    val bottomLeftCorner = cornerCenter(-halfW, halfH)
    val bottomRightCorner = cornerCenter(halfW, halfH)

    Canvas(
        modifier = Modifier
            .offset(
                x = (centerXVal - halfW).dp,
                y = (centerYVal - halfH).dp
            )
            .size(width = frameWidthVal.dp, height = frameHeightVal.dp)
            .graphicsLayer { rotationZ = item.rotationDeg.toFloat() }
    ) {
        val r = 10.dp.toPx()
        drawRoundRect(
            color = Color(0xE0FCF7ED),
            size = Size(size.width, size.height),
            cornerRadius = CornerRadius(r, r),
            style = Stroke(width = 3.2.dp.toPx())
        )
        drawRoundRect(
            color = colors.lavender.copy(alpha = 0.92f),
            size = Size(size.width, size.height),
            cornerRadius = CornerRadius(r, r),
            style = Stroke(
                width = 1.6.dp.toPx(),
                cap = StrokeCap.Round,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.5.dp.toPx(), 3.5.dp.toPx()))
            )
        )
    }

    GizmoCornerButton(
        centerXVal = topLeftCorner.first,
        centerYVal = topLeftCorner.second,
        icon = Icons.Default.Close,
        tint = Color(0xFFCC5747),
        label = L10n.text("editor.selection.delete", lang),
        onClick = {
            PeelHaptics.soft(context, 0.6f)
            onDeletePiece()
        }
    )

    GizmoCornerButton(
        centerXVal = topRightCorner.first,
        centerYVal = topRightCorner.second,
        icon = Icons.Default.FlipToFront,
        tint = Color(0xFF332B26),
        label = L10n.text("editor.selection.bringFront", lang),
        onClick = {
            PeelHaptics.selection(context)
            onBringToFront()
        }
    )

    if (item.isFreeTextPiece()) {
        GizmoCornerButton(
            centerXVal = bottomLeftCorner.first,
            centerYVal = bottomLeftCorner.second,
            icon = Icons.Default.Edit,
            tint = Color(0xFF7361A3),
            label = L10n.text("editor.textBox.edit", lang),
            onClick = {
                PeelHaptics.selection(context)
                onEditTextBox()
            }
        )
    }

    val centerPx = Offset(
        with(density) { centerXVal.dp.toPx() },
        with(density) { centerYVal.dp.toPx() }
    )
    val handleTopLeftXVal = bottomRightCorner.first - 21f
    val handleTopLeftYVal = bottomRightCorner.second - 21f
    val handleTopLeftPx = Offset(
        with(density) { handleTopLeftXVal.dp.toPx() },
        with(density) { handleTopLeftYVal.dp.toPx() }
    )
    val latestItem by rememberUpdatedState(item)
    val latestCenterPx by rememberUpdatedState(centerPx)
    val latestHandleOriginPx by rememberUpdatedState(handleTopLeftPx)

    var startDistance by remember { mutableFloatStateOf(1f) }
    var startAngle by remember { mutableFloatStateOf(0f) }
    var startWidthRatio by remember { mutableStateOf(0.26) }
    var startRotationDeg by remember { mutableStateOf(0.0) }
    var liveTransformedItem by remember { mutableStateOf<CanvasItem?>(null) }
    val resizeLabel = L10n.text("editor.selection.resizeRotate", lang)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .offset(x = handleTopLeftXVal.dp, y = handleTopLeftYVal.dp)
            .size(42.dp)
            .semantics {
                role = Role.Button
                contentDescription = resizeLabel
            }
            .pointerInput(item.id, pageWidthPx) {
                detectDragGestures(
                    onDragStart = { startLocal ->
                        val touchStage = latestHandleOriginPx + startLocal
                        val vx = touchStage.x - latestCenterPx.x
                        val vy = touchStage.y - latestCenterPx.y
                        startDistance = max(18f, hypot(vx, vy))
                        startAngle = atan2(vy, vx)
                        startWidthRatio = latestItem.widthRatio
                        startRotationDeg = latestItem.rotationDeg
                        liveTransformedItem = latestItem
                        onBeforeCanvasMutation()
                        onGestureActiveDelta(1)
                        PeelHaptics.soft(context, 0.42f)
                    },
                    onDrag = { change, _ ->
                        change.consume()
                        val touchStage = latestHandleOriginPx + change.position
                        val vx = touchStage.x - latestCenterPx.x
                        val vy = touchStage.y - latestCenterPx.y
                        val dist = max(18f, hypot(vx, vy))
                        val ang = atan2(vy, vx)

                        val cur = liveTransformedItem ?: latestItem
                        val scaleFactor = (dist / max(18f, startDistance)).toDouble()
                        val minRatio = if (cur.isFreeTextPiece()) 0.16 else 0.12
                        val maxRatio = if (cur.isFreeTextPiece()) 0.92 else 0.84
                        val nextRatio = (startWidthRatio * scaleFactor).coerceIn(minRatio, maxRatio)

                        var angleDelta = (ang - startAngle).toDouble() * 180.0 / PI
                        if (angleDelta > 180.0) angleDelta -= 360.0
                        if (angleDelta < -180.0) angleDelta += 360.0
                        var nextRot = startRotationDeg + angleDelta
                        if (abs(nextRot) < 2.5) {
                            if (abs(cur.rotationDeg) >= 2.5) {
                                PeelHaptics.ratchetTick(context)
                            }
                            nextRot = 0.0
                        }

                        val nextItem = cur.copy(
                            widthRatio = nextRatio,
                            rotationDeg = nextRot
                        )
                        liveTransformedItem = nextItem
                        onUpdatePieceLive(nextItem)
                    },
                    onDragEnd = {
                        onGestureActiveDelta(-1)
                        PeelHaptics.soft(context, 0.65f)
                        val committed = liveTransformedItem ?: latestItem
                        liveTransformedItem = null
                        onCommitPieceTransform(committed)
                    },
                    onDragCancel = {
                        onGestureActiveDelta(-1)
                        val committed = liveTransformedItem ?: latestItem
                        liveTransformedItem = null
                        onCommitPieceTransform(committed)
                    }
                )
            }
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(34.dp)
                .shadow(3.5.dp, CircleShape)
                .clip(CircleShape)
                .background(Color(0xFA8C7AC2))
                .border(1.2.dp, Color(0xEBFCFAF2), CircleShape)
        ) {
            Icon(
                imageVector = Icons.Default.OpenInFull,
                contentDescription = null,
                tint = Color(0xFFFCFAF5),
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun GizmoCornerButton(
    centerXVal: Float,
    centerYVal: Float,
    icon: ImageVector,
    tint: Color,
    label: String,
    onClick: () -> Unit
) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .offset(x = (centerXVal - 21f).dp, y = (centerYVal - 21f).dp)
            .size(42.dp)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onClick
            )
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(34.dp)
                .shadow(3.5.dp, CircleShape)
                .clip(CircleShape)
                .background(Color(0xFAFCF9F0))
                .border(1.1.dp, Color(0xCCAD9478), CircleShape)
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = tint,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun TextPlacementStageOverlay(
    pageWidthPx: Float,
    refPageHeightPx: Float,
    lavenderColor: Color,
    onPlaceTextBoxAt: (normX: Double, normY: Double) -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .pointerInput(pageWidthPx, refPageHeightPx) {
                detectTapGestures { tapOffset ->
                    val safeW = max(1f, pageWidthPx)
                    val safeRefH = max(1f, refPageHeightPx)
                    val normX = (tapOffset.x / safeW).toDouble().coerceIn(0.08, 0.92)
                    val normY = (tapOffset.y / safeRefH).toDouble()
                        .coerceIn(0.06, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
                    onPlaceTextBoxAt(normX, normY)
                }
            }
    ) {
        Canvas(
            modifier = Modifier
                .fillMaxSize()
                .padding(4.dp)
        ) {
            val r = 16.dp.toPx()
            drawRoundRect(
                color = lavenderColor.copy(alpha = 0.72f),
                cornerRadius = CornerRadius(r, r),
                style = Stroke(
                    width = 1.6.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx()))
                )
            )
        }
    }
}
