package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import kotlin.math.max
import kotlin.math.min

internal class LeftPointingTagShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = size.width
        val h = size.height
        val r = with(density) { 3.dp.toPx() }
        val chamfer = min(with(density) { 9.dp.toPx() }, h * 0.38f)
        val path = Path().apply {
            moveTo(chamfer, 0f)
            lineTo(w - r, 0f)
            quadraticTo(w, 0f, w, r)
            lineTo(w, h - r)
            quadraticTo(w, h, w - r, h)
            lineTo(chamfer, h)
            lineTo(0f, h * 0.5f)
            close()
        }
        return Outline.Generic(path)
    }
}

internal class RibbonTailShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = size.width
        val h = size.height
        val notch = min(with(density) { 6.dp.toPx() }, h * 0.2f)
        val path = Path().apply {
            moveTo(0f, 0f)
            lineTo(w, 0f)
            lineTo(w, h)
            lineTo(w * 0.5f, h - notch)
            lineTo(0f, h)
            close()
        }
        return Outline.Generic(path)
    }
}

internal class BestValueRibbonShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = size.width
        val h = size.height
        val r = with(density) { 4.dp.toPx() }
        val notch = min(with(density) { 7.dp.toPx() }, h * 0.35f)
        val path = Path().apply {
            moveTo(0f, 0f)
            lineTo(w - r, 0f)
            quadraticTo(w, 0f, w, r)
            lineTo(w, h - r)
            quadraticTo(w, h, w - r, h)
            lineTo(0f, h)
            lineTo(notch, h * 0.5f)
            close()
        }
        return Outline.Generic(path)
    }
}

internal class CottonTicketShape(
    private val cornerRadiusDp: Float = 14f,
    private val notchRadiusDp: Float = 8f,
    private val insetDp: Float = 0f
) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val insetPx = with(density) { insetDp.dp.toPx() }
        val rawCr = with(density) { cornerRadiusDp.dp.toPx() }
        val rawNr = with(density) { notchRadiusDp.dp.toPx() }
        return Outline.Generic(buildTicketPath(size.width, size.height, insetPx, rawCr, rawNr))
    }

    companion object {
        fun buildTicketPath(
            totalW: Float,
            totalH: Float,
            insetPx: Float,
            rawCr: Float,
            rawNr: Float
        ): Path {
            val left = insetPx
            val top = insetPx
            val right = max(left + 4f, totalW - insetPx)
            val bottom = max(top + 4f, totalH - insetPx)
            val h = bottom - top
            val cr = max(2f, min(rawCr - insetPx * 0.4f, h * 0.28f))
            val nr = max(3f, min(rawNr, h * 0.22f))
            val midY = (top + bottom) * 0.5f

            return Path().apply {
                moveTo(left + cr, top)
                lineTo(right - cr, top)
                quadraticTo(right, top, right, top + cr)
                lineTo(right, midY - nr)
                arcTo(
                    rect = Rect(right - nr, midY - nr, right + nr, midY + nr),
                    startAngleDegrees = 270f,
                    sweepAngleDegrees = -180f,
                    forceMoveTo = false
                )
                lineTo(right, bottom - cr)
                quadraticTo(right, bottom, right - cr, bottom)
                lineTo(left + cr, bottom)
                quadraticTo(left, bottom, left, bottom - cr)
                lineTo(left, midY + nr)
                arcTo(
                    rect = Rect(left - nr, midY - nr, left + nr, midY + nr),
                    startAngleDegrees = 90f,
                    sweepAngleDegrees = -180f,
                    forceMoveTo = false
                )
                lineTo(left, top + cr)
                quadraticTo(left, top, left + cr, top)
                close()
            }
        }
    }
}

internal class ArchedCottagePortalShape(
    private val bottomCornerDp: Float = 16f,
    private val insetDp: Float = 0f
) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val insetPx = with(density) { insetDp.dp.toPx() }
        val bottomCr = with(density) { bottomCornerDp.dp.toPx() }
        val left = insetPx
        val top = insetPx
        val right = max(left + 8f, size.width - insetPx)
        val bottom = max(top + 8f, size.height - insetPx)
        val w = right - left
        val archRadius = w * 0.5f
        val archCenterY = top + archRadius
        val br = min(bottomCr, min(w * 0.2f, max(0f, bottom - archCenterY)))

        val path = Path().apply {
            moveTo(left, archCenterY)
            arcTo(
                rect = Rect(left, top, right, top + w),
                startAngleDegrees = 180f,
                sweepAngleDegrees = 180f,
                forceMoveTo = false
            )
            lineTo(right, bottom - br)
            quadraticTo(right, bottom, right - br, bottom)
            lineTo(left + br, bottom)
            quadraticTo(left, bottom, left, bottom - br)
            close()
        }
        return Outline.Generic(path)
    }
}

internal class CapsuleHalfShape(private val isTop: Boolean) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val r = size.height
        val roundRect = if (isTop) {
            RoundRect(
                rect = Rect(0f, 0f, size.width, size.height),
                topLeft = CornerRadius(r, r),
                topRight = CornerRadius(r, r)
            )
        } else {
            RoundRect(
                rect = Rect(0f, 0f, size.width, size.height),
                bottomLeft = CornerRadius(r, r),
                bottomRight = CornerRadius(r, r)
            )
        }
        val path = Path().apply { addRoundRect(roundRect) }
        return Outline.Generic(path)
    }
}

internal class CapsuleSparkleShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val cx = size.width * 0.5f
        val cy = size.height * 0.5f
        val rx = size.width * 0.5f
        val ry = size.height * 0.5f
        val inner = 0.28f
        val path = Path().apply {
            moveTo(cx, cy - ry)
            quadraticTo(cx + rx * inner, cy - ry * inner, cx + rx, cy)
            quadraticTo(cx + rx * inner, cy + ry * inner, cx, cy + ry)
            quadraticTo(cx - rx * inner, cy + ry * inner, cx - rx, cy)
            quadraticTo(cx - rx * inner, cy - ry * inner, cx, cy - ry)
            close()
        }
        return Outline.Generic(path)
    }
}

@Composable
internal fun MarketSheetTopBar(
    title: String,
    closeLabel: String,
    onClose: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current

    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 6.dp)
    ) {
        MarketClosePillButton(
            label = closeLabel,
            onClick = {
                PeelHaptics.soft(context)
                onClose()
            },
            modifier = Modifier.align(Alignment.CenterStart)
        )

        if (title.isNotBlank()) {
            Text(
                text = title,
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = 96.dp)
            )
        }
    }
}

@Composable
internal fun MarketClosePillButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        modifier = modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 36.dp)
            .shadow(2.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(CircleShape)
            .background(colors.paperCream.copy(alpha = 0.96f))
            .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)), CircleShape)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 7.dp)
    ) {
        Icon(
            imageVector = Icons.Default.Close,
            contentDescription = label,
            tint = colors.ink,
            modifier = Modifier.size(14.dp)
        )
        Text(
            text = label,
            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
            color = colors.ink,
            maxLines = 1
        )
    }
}

@Composable
internal fun <T> WoodenCubbyShelf(
    items: List<T>,
    modifier: Modifier = Modifier,
    itemContent: @Composable (T) -> Unit
) {
    val colors = Palette.current
    val rows = items.chunked(2)
    val outerShape = RoundedCornerShape(16.dp)
    val innerShape = RoundedCornerShape(12.dp)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .shadow(8.dp, outerShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(outerShape)
            .background(
                Brush.verticalGradient(
                    colors = listOf(colors.woodWarm, colors.woodWarm.copy(alpha = 0.88f))
                )
            )
            .border(BorderStroke(1.6.dp, colors.woodDark.copy(alpha = 0.78f)), outerShape)
            .padding(7.dp)
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(innerShape)
        ) {
            rows.forEachIndexed { rowIndex, rowItems ->
                WoodenCubbyRow(rowItems = rowItems, itemContent = itemContent)
                WoodenShelfPlank(isBottom = rowIndex == rows.lastIndex)
            }
        }
    }
}

@Composable
private fun <T> WoodenCubbyRow(
    rowItems: List<T>,
    itemContent: @Composable (T) -> Unit
) {
    val colors = Palette.current
    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Bottom,
        modifier = Modifier
            .fillMaxWidth()
            .background(
                Brush.verticalGradient(
                    colors = listOf(
                        colors.woodDark.copy(alpha = 0.90f),
                        colors.woodDark.copy(alpha = 0.72f),
                        colors.woodWarm.copy(alpha = 0.50f)
                    )
                )
            )
            .padding(horizontal = 10.dp, vertical = 12.dp)
    ) {
        Box(modifier = Modifier.weight(1f)) {
            itemContent(rowItems[0])
        }
        Box(modifier = Modifier.weight(1f)) {
            if (rowItems.size > 1) {
                itemContent(rowItems[1])
            } else {
                Spacer(modifier = Modifier.fillMaxWidth())
            }
        }
    }
}

@Composable
private fun WoodenShelfPlank(isBottom: Boolean) {
    val colors = Palette.current
    Column(modifier = Modifier.fillMaxWidth()) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.5.dp)
                .background(colors.cottageGlow.copy(alpha = 0.32f))
        )
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(if (isBottom) 8.dp else 10.dp)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(colors.woodWarm, colors.woodDark.copy(alpha = 0.85f))
                    )
                )
        )
        if (!isBottom) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(2.dp)
                    .background(colors.ink.copy(alpha = 0.18f))
            )
        }
    }
}

@Composable
internal fun RuledLedgerPaperBackground(
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit
) {
    val colors = Palette.current
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.paperCream)
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val step = 28.dp.toPx()
            val strokeW = 0.75.dp.toPx()
            var y = 18.dp.toPx()
            while (y < size.height) {
                drawLine(
                    color = colors.stitchLine.copy(alpha = 0.28f),
                    start = Offset(0f, y),
                    end = Offset(size.width, y),
                    strokeWidth = strokeW
                )
                y += step
            }
        }
        PaperGrainOverlay(opacity = 0.06f, seed = 0x4C454447L, modifier = Modifier.matchParentSize())
        content()
    }
}
