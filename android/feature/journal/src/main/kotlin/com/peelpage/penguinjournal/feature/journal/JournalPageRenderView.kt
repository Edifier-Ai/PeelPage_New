package com.peelpage.penguinjournal.feature.journal

import android.graphics.BlurMaskFilter
import android.graphics.Paint
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.PaperBackground
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.theme.LightPeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

@Composable
internal fun JournalPageRenderView(
    entry: JournalEntryEntity,
    attachments: List<JournalAttachmentEntity>,
    lang: String,
    pageWidthDp: Dp = 360.dp,
    blurText: Boolean = false,
    forceLight: Boolean = false,
    modifier: Modifier = Modifier
) {
    val density = LocalDensity.current
    val colors = if (forceLight) LightPeelColors else Palette.current
    val scaleRatio = pageWidthDp.value / 390f
    val composerInsetDp = (10f * scaleRatio).dp
    val composerWidthDp = max(140f, pageWidthDp.value - composerInsetDp.value * 2f).dp
    val refPageHeightDp = (composerWidthDp.value * 1.38f).dp
    val bodyHorizontalInsetDp = (29f * scaleRatio).dp

    val (cleanBody, cleanSpans) = remember(entry.bodyText, entry.bodySpansJson) {
        val rawText = entry.bodyText.ifBlank { entry.plainTextPreview }
        EditorRichTextHelper.upgradeLegacyChecklists(rawText, entry.bodySpans)
    }
    val styledBody = remember(cleanBody, cleanSpans, colors) {
        EditorRichTextHelper.buildStyledAnnotatedString(cleanBody, cleanSpans, colors)
    }
    val canvasItems = remember(entry.canvasLayoutJSON) {
        entry.canvasDocument()
            .removingLockedItems()
            .items
            .sortedBy { it.zIndex }
    }
    val attachmentsMap = remember(attachments) {
        attachments.associateBy { it.id }
    }

    var measuredBodyHeightPx by remember { mutableIntStateOf(0) }
    val bodyHeightDp = with(density) { measuredBodyHeightPx.toDp() }
    val lowestCollageDp = remember(canvasItems, composerWidthDp, refPageHeightDp, scaleRatio) {
        estimateLowestCollageBottomDp(
            items = canvasItems,
            composerWidthVal = composerWidthDp.value,
            refPageHeightVal = refPageHeightDp.value,
            defaultFontSize = entry.fontSize,
            scaleRatio = scaleRatio
        ).dp
    }
    val minStageDp = (refPageHeightDp.value * 0.88f).dp
    val textBottomDp = if (cleanBody.isBlank()) {
        (24f * scaleRatio).dp
    } else {
        bodyHeightDp + (44f * scaleRatio).dp
    }
    val stageHeightDp = max(minStageDp.value, max(textBottomDp.value, lowestCollageDp.value)).dp

    PaperBackground(
        themeId = entry.paperThemeId,
        forceLight = forceLight,
        modifier = modifier.width(pageWidthDp)
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy((10f * scaleRatio).dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        start = (20f * scaleRatio).dp,
                        end = (20f * scaleRatio).dp,
                        top = (18f * scaleRatio).dp,
                        bottom = (10f * scaleRatio).dp
                    )
            ) {
                StickerArtwork(
                    assetKey = entry.moodStickerId,
                    size = (44f * scaleRatio).dp
                )
                Column(
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = JournalDateFormatter.editorHeaderDate(entry.entryDateKey, lang),
                        style = PeelTypography.body(
                            sizeSp = max(10f, 12.5f * scaleRatio),
                            weight = FontWeight.SemiBold
                        ),
                        color = colors.inkSecondary
                    )
                    if (entry.title.isNotBlank()) {
                        PrivacyBlurrableText(
                            rawText = entry.title.trim(),
                            annotatedText = null,
                            style = PeelTypography.cardTitle,
                            color = colors.ink,
                            blurEnabled = blurText,
                            blurRadiusDp = 7.dp,
                            maxWidthDp = (pageWidthDp.value - 96f * scaleRatio).dp
                        )
                    }
                }
            }

            HorizontalDivider(
                color = colors.stitchLine.copy(alpha = 0.38f),
                thickness = 0.8.dp,
                modifier = Modifier.padding(horizontal = (20f * scaleRatio).dp)
            )

            Box(
                modifier = Modifier
                    .width(pageWidthDp)
                    .height(stageHeightDp)
            ) {
                if (cleanBody.isNotBlank()) {
                    val bodyFontSize = max(12.5f, entry.fontSize.toFloat() * scaleRatio)
                    val bodySpacing = max(4f, entry.lineSpacing.toFloat() * scaleRatio)
                    val bodyStyle = PeelTypography.journalFont(
                        fontId = entry.fontID,
                        sizeSp = bodyFontSize,
                        lineSpacingSp = bodySpacing
                    )
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(
                                horizontal = bodyHorizontalInsetDp,
                                vertical = (10f * scaleRatio).dp
                            )
                            .onSizeChanged { measuredBodyHeightPx = it.height }
                    ) {
                        PrivacyBlurrableText(
                            rawText = cleanBody,
                            annotatedText = styledBody,
                            style = bodyStyle,
                            color = colors.ink,
                            blurEnabled = blurText,
                            blurRadiusDp = 7.dp,
                            maxWidthDp = (pageWidthDp.value - bodyHorizontalInsetDp.value * 2f).dp
                        )
                    }
                }

                for (item in canvasItems) {
                    RenderedCanvasElement(
                        item = item,
                        attachment = item.attachmentId?.let { attachmentsMap[it] },
                        defaultFontId = entry.fontID,
                        defaultFontSize = entry.fontSize,
                        composerInsetVal = composerInsetDp.value,
                        composerWidthVal = composerWidthDp.value,
                        refPageHeightVal = refPageHeightDp.value,
                        scaleRatio = scaleRatio,
                        blurText = blurText,
                        colors = colors
                    )
                }
            }
        }
    }
}

internal fun estimateLowestCollageBottomDp(
    items: List<CanvasItem>,
    composerWidthVal: Float,
    refPageHeightVal: Float,
    defaultFontSize: Double,
    scaleRatio: Float
): Float {
    var lowest = 0f
    for (item in items) {
        val w = max(36f * scaleRatio, composerWidthVal * item.widthRatio.toFloat())
        val h = estimateRenderedItemHeightVal(item, w, defaultFontSize, scaleRatio)
        val rad = item.rotationDeg * PI / 180.0
        val halfH = ((abs(w * sin(rad)) + abs(h * cos(rad))) * 0.5).toFloat()
        val centerY = refPageHeightVal * item.y.toFloat()
        lowest = max(lowest, centerY + halfH + 28f * scaleRatio)
    }
    return lowest
}

internal fun estimateRenderedItemHeightVal(
    item: CanvasItem,
    widthVal: Float,
    defaultFontSize: Double,
    scaleRatio: Float
): Float {
    if (item.type == "polaroid_photo" || item.attachmentId != null) {
        return widthVal * 1.18f
    }
    if (item.isFreeTextPiece()) {
        val text = item.caption.orEmpty()
        val fontSize = ((item.fontSize ?: defaultFontSize).toFloat() * scaleRatio).coerceAtLeast(10f)
        val lineH = fontSize * 1.35f
        val charsPerLine = max(6, (widthVal / (fontSize * 0.62f)).toInt())
        val lines = text.split("\n").sumOf { seg ->
            max(1, ceil(seg.length.toDouble() / charsPerLine.toDouble()).toInt())
        }
        val estimated = lines * lineH + 24f * scaleRatio
        return when {
            item.type == "sticky_note" -> max(max(widthVal * 0.88f, 96f * scaleRatio), estimated)
            FreeTextBackdropStyle.resolved(item) == FreeTextBackdropStyle.STICKY_BUTTER ->
                max(max(widthVal * 0.68f, 82f * scaleRatio), estimated)
            else -> max(38f * scaleRatio, estimated)
        }
    }
    if (item.type == "washi_tape" || item.stickerId?.startsWith("tape_") == true) {
        return max(16f * scaleRatio, widthVal * 0.28f)
    }
    return widthVal
}

@Composable
private fun RenderedCanvasElement(
    item: CanvasItem,
    attachment: JournalAttachmentEntity?,
    defaultFontId: String,
    defaultFontSize: Double,
    composerInsetVal: Float,
    composerWidthVal: Float,
    refPageHeightVal: Float,
    scaleRatio: Float,
    blurText: Boolean,
    colors: PeelColors
) {
    val itemWidthVal = max(36f * scaleRatio, composerWidthVal * item.widthRatio.toFloat())
    val itemHeightVal = estimateRenderedItemHeightVal(item, itemWidthVal, defaultFontSize, scaleRatio)
    val centerXVal = composerInsetVal + composerWidthVal * item.x.toFloat()
    val centerYVal = refPageHeightVal * item.y.toFloat()
    val topLeftX = (centerXVal - itemWidthVal * 0.5f).dp
    val topLeftY = (centerYVal - itemHeightVal * 0.5f).dp

    Box(
        modifier = Modifier
            .offset(x = topLeftX, y = topLeftY)
            .width(itemWidthVal.dp)
            .graphicsLayer { rotationZ = item.rotationDeg.toFloat() }
    ) {
        when {
            attachment != null || item.type == "polaroid_photo" -> {
                RenderedPolaroidPiece(
                    item = item,
                    attachment = attachment,
                    widthVal = itemWidthVal,
                    scaleRatio = scaleRatio,
                    blurText = blurText,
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
                    scaleRatio = scaleRatio,
                    blurText = blurText,
                    colors = colors
                )
            }
            item.type == "washi_tape" || item.stickerId?.startsWith("tape_") == true -> {
                val h = max(16f * scaleRatio, itemWidthVal * 0.28f).dp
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

@Composable
internal fun RenderedPolaroidPiece(
    item: CanvasItem,
    attachment: JournalAttachmentEntity?,
    widthVal: Float,
    scaleRatio: Float,
    blurText: Boolean,
    colors: PeelColors
) {
    val context = LocalContext.current
    val cardHeightVal = widthVal * 1.18f
    val insetSide = (9f * scaleRatio).dp
    val insetTop = (9f * scaleRatio).dp
    val chinVal = max(22f * scaleRatio, cardHeightVal * 0.16f)
    val photoW = max(12f, widthVal - 18f * scaleRatio).dp
    val photoH = max(12f, cardHeightVal - 9f * scaleRatio - chinVal).dp
    val filePath = attachment?.let { it.filePath.ifBlank { it.thumbnailPath } }
    val bmp = remember(context, filePath) {
        filePath?.let { AssetBitmapCache.load(context, it) }
    }
    val frameShape = RoundedCornerShape((5f * scaleRatio).dp)

    Box(modifier = Modifier.width(widthVal.dp)) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier
                .size(width = widthVal.dp, height = cardHeightVal.dp)
                .shadow(4.dp, frameShape, ambientColor = colors.shadow.copy(alpha = 0.22f))
                .clip(frameShape)
                .background(Color(0xFFFDFAF6))
                .border(0.8.dp, Color(0x7AB8A38A), frameShape)
        ) {
            Box(
                modifier = Modifier
                    .padding(top = insetTop, start = insetSide, end = insetSide)
                    .size(width = photoW, height = photoH)
                    .clip(RoundedCornerShape((2f * scaleRatio).dp))
                    .background(colors.elevated)
            ) {
                if (bmp != null) {
                    Image(
                        bitmap = bmp,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.size(width = photoW, height = photoH)
                    )
                }
            }

            val cap = item.caption?.trim().orEmpty()
            if (cap.isNotEmpty()) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(chinVal.dp)
                        .padding(horizontal = insetSide)
                ) {
                    PrivacyBlurrableText(
                        rawText = cap,
                        annotatedText = null,
                        style = PeelTypography.body(
                            sizeSp = max(8.5f, 9.5f * scaleRatio),
                            weight = FontWeight.Medium
                        ),
                        color = Color(0xFF3D332E),
                        blurEnabled = blurText,
                        blurRadiusDp = 5.dp,
                        maxWidthDp = photoW,
                        maxLines = 1,
                        textAlign = TextAlign.Center
                    )
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = max(52f * scaleRatio, widthVal * 0.46f).dp,
            height = (19f * scaleRatio).dp,
            rotationDegrees = -2.75f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8.5f * scaleRatio).dp)
        )
    }
}

@Composable
internal fun RenderedFreeTextPiece(
    item: CanvasItem,
    defaultFontId: String,
    defaultFontSize: Double,
    widthVal: Float,
    minHeightVal: Float,
    scaleRatio: Float,
    blurText: Boolean,
    colors: PeelColors
) {
    val backdrop = FreeTextBackdropStyle.resolved(item)
    val inkColor = FreeTextInkToken.resolved(item).resolveColor(colors)
    val alignment = FreeTextAlignment.resolved(item)
    val fontSizeSp = max(10f, (item.fontSize ?: defaultFontSize).toFloat() * scaleRatio)
    val style = PeelTypography.journalFont(
        fontId = item.fontID ?: defaultFontId,
        sizeSp = fontSizeSp,
        lineSpacingSp = 4f * scaleRatio,
        isBold = item.isBold == true,
        isItalic = item.isItalic == true
    ).copy(textAlign = alignment.textAlign)

    val padH = when (backdrop) {
        FreeTextBackdropStyle.PLAIN -> (8f * scaleRatio).dp
        FreeTextBackdropStyle.STICKY_BUTTER -> (11f * scaleRatio).dp
        else -> (12f * scaleRatio).dp
    }
    val padV = when (backdrop) {
        FreeTextBackdropStyle.PLAIN -> (6f * scaleRatio).dp
        FreeTextBackdropStyle.TAPE_LABEL -> (7f * scaleRatio).dp
        FreeTextBackdropStyle.PAPER_CARD -> (10f * scaleRatio).dp
        FreeTextBackdropStyle.STICKY_BUTTER -> (12f * scaleRatio).dp
    }

    val shape = when (backdrop) {
        FreeTextBackdropStyle.PLAIN -> RoundedCornerShape(4.dp)
        FreeTextBackdropStyle.PAPER_CARD -> RoundedCornerShape((10f * scaleRatio).dp)
        FreeTextBackdropStyle.TAPE_LABEL -> RoundedCornerShape((6f * scaleRatio).dp)
        FreeTextBackdropStyle.STICKY_BUTTER -> RoundedCornerShape((8f * scaleRatio).dp)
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
                .padding(horizontal = padH, vertical = padV)
        ) {
            PrivacyBlurrableText(
                rawText = item.caption?.trim().orEmpty(),
                annotatedText = null,
                style = style,
                color = inkColor,
                blurEnabled = blurText,
                blurRadiusDp = 5.5.dp,
                maxWidthDp = max(24f, widthVal - padH.value * 2f).dp,
                textAlign = alignment.textAlign
            )
        }

        if (backdrop == FreeTextBackdropStyle.STICKY_BUTTER) {
            WashiTapeStrip(
                style = WashiTapeStyle.LAVENDER,
                width = min(44f * scaleRatio, widthVal * 0.36f).dp,
                height = (12f * scaleRatio).dp,
                rotationDegrees = 1.8f,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .offset(y = (-6f * scaleRatio).dp)
            )
        }
    }
}

// Why: Compose Modifier.blur requires API 31+; BlurMaskFilter on nativeCanvas provides Gaussian blur on API 26..35.
@Composable
internal fun PrivacyBlurrableText(
    rawText: String,
    annotatedText: AnnotatedString?,
    style: TextStyle,
    color: Color,
    blurEnabled: Boolean,
    blurRadiusDp: Dp,
    maxWidthDp: Dp,
    maxLines: Int = Int.MAX_VALUE,
    textAlign: TextAlign = TextAlign.Start
) {
    if (!blurEnabled) {
        if (annotatedText != null) {
            Text(
                text = annotatedText,
                style = style,
                color = color,
                maxLines = maxLines,
                overflow = TextOverflow.Ellipsis,
                textAlign = textAlign
            )
        } else {
            Text(
                text = rawText,
                style = style,
                color = color,
                maxLines = maxLines,
                overflow = TextOverflow.Ellipsis,
                textAlign = textAlign
            )
        }
        return
    }

    if (rawText.isEmpty()) return
    val density = LocalDensity.current
    val widthPx = with(density) { maxWidthDp.toPx().toInt().coerceAtLeast(32) }
    val textSizePx = with(density) { style.fontSize.toPx() }
    val blurPx = with(density) { blurRadiusDp.toPx().coerceAtLeast(1f) }
    val layoutAlign = when (textAlign) {
        TextAlign.Center -> Layout.Alignment.ALIGN_CENTER
        TextAlign.End, TextAlign.Right -> Layout.Alignment.ALIGN_OPPOSITE
        else -> Layout.Alignment.ALIGN_NORMAL
    }

    val staticLayout = remember(rawText, widthPx, textSizePx, blurPx, color, maxLines, layoutAlign) {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color.toArgb()
            this.textSize = textSizePx
            this.isFakeBoldText = style.fontWeight == FontWeight.Bold || style.fontWeight == FontWeight.SemiBold
            this.maskFilter = BlurMaskFilter(blurPx, BlurMaskFilter.Blur.NORMAL)
        }
        StaticLayout.Builder
            .obtain(rawText, 0, rawText.length, paint, widthPx)
            .setAlignment(layoutAlign)
            .setMaxLines(maxLines)
            .setIncludePad(false)
            .build()
    }
    val heightDp = with(density) { (staticLayout.height + (blurPx * 2f).toInt()).toDp() }

    Canvas(
        modifier = Modifier
            .width(maxWidthDp)
            .height(heightDp)
    ) {
        drawIntoCanvas { canvas ->
            canvas.nativeCanvas.save()
            canvas.nativeCanvas.translate(0f, blurPx * 0.5f)
            staticLayout.draw(canvas.nativeCanvas)
            canvas.nativeCanvas.restore()
        }
    }
}
