package com.peelpage.penguinjournal.core.designsystem.component

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import java.util.UUID
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun PaperGrainOverlay(
    opacity: Float = 0.055f,
    seed: Long = 0x5045454CL,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val grainTile = remember(context) { AssetBitmapCache.load(context, "paper_grain_tile") }
    val effectiveAlpha = if (colors.isDark) opacity * 0.7f else opacity
    val blendMode = if (colors.isDark) BlendMode.Screen else BlendMode.Multiply

    Canvas(modifier = modifier.fillMaxSize()) {
        val w = size.width
        val h = size.height
        if (w <= 0f || h <= 0f) return@Canvas

        if (grainTile != null && grainTile.width > 0 && grainTile.height > 0) {
            val tw = grainTile.width
            val th = grainTile.height
            var y = 0
            while (y < h.toInt()) {
                var x = 0
                val drawH = min(th, h.toInt() - y)
                while (x < w.toInt()) {
                    val drawW = min(tw, w.toInt() - x)
                    drawImage(
                        image = grainTile,
                        srcOffset = IntOffset.Zero,
                        srcSize = IntSize(drawW, drawH),
                        dstOffset = IntOffset(x, y),
                        dstSize = IntSize(drawW, drawH),
                        alpha = effectiveAlpha,
                        blendMode = blendMode
                    )
                    x += tw
                }
                y += th
            }
        } else {
            val count = ((w * h) / 1600f).toInt().coerceIn(36, 220)
            var state = seed.toULong()
            repeat(count) {
                state += 0x9E3779B97F4A7C15uL
                var z = state
                z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
                z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
                z = z xor (z shr 31)
                val px = ((z and 0xFFFFuL).toFloat() / 65535f) * w
                val py = (((z shr 16) and 0xFFFFuL).toFloat() / 65535f) * h
                drawCircle(
                    color = colors.ink.copy(alpha = effectiveAlpha),
                    radius = 1.1f,
                    center = Offset(px, py)
                )
            }
        }
    }
}

@Composable
fun PaperBackground(
    themeId: String,
    modifier: Modifier = Modifier,
    forceLight: Boolean = false,
    content: @Composable BoxScope.() -> Unit = {}
) {
    val context = LocalContext.current
    val palette = Palette.current
    val isDark = palette.isDark && !forceLight

    val baseColor = when (themeId) {
        "paper_kraft" -> if (isDark) Color(0xFF6B5744) else Color(0xFFDBC29E)
        "paper_oat_ruled" -> if (isDark) Color(0xFF26231E) else Color(0xFFF8F2E6)
        "paper_blush_floral" -> if (isDark) Color(0xFF2A2123) else Color(0xFFFDF4F4)
        "paper_glacier_lined" -> if (isDark) Color(0xFF1D252B) else Color(0xFFF1F7FB)
        "paper_botanical_herb" -> if (isDark) Color(0xFF202520) else Color(0xFFF7F5EC)
        "paper_lavender_dream" -> if (isDark) Color(0xFF25212B) else Color(0xFFF7F3FB)
        "paper_starry_parchment" -> if (isDark) Color(0xFF27231D) else Color(0xFFFAF3E4)
        "paper_honey_gingham" -> if (isDark) Color(0xFF28251E) else Color(0xFFFEFBF1)
        "paper_airmail_vintage" -> if (isDark) Color(0xFF25221F) else Color(0xFFFAF5EA)
        "paper_music_manuscript" -> if (isDark) Color(0xFF24221F) else Color(0xFFFAF7F0)
        "paper_matcha_washi" -> if (isDark) Color(0xFF1E261F) else Color(0xFFF2F6EE)
        else -> if (isDark) Color(0xFF22201C) else Color(0xFFFAF5EA)
    }

    val artKey = when (themeId) {
        "paper_oat_ruled" -> "paper_art_oat_ruled"
        "paper_blush_floral" -> "paper_art_blush_floral"
        "paper_glacier_lined" -> "paper_art_glacier_lined"
        "paper_botanical_herb" -> "paper_art_botanical_herb"
        "paper_lavender_dream" -> "paper_art_lavender_dream"
        "paper_starry_parchment" -> "paper_art_starry_parchment"
        "paper_honey_gingham" -> "paper_art_honey_gingham"
        "paper_airmail_vintage" -> "paper_art_airmail_vintage"
        "paper_music_manuscript" -> "paper_art_music_manuscript"
        "paper_matcha_washi" -> "paper_art_matcha_washi"
        else -> null
    }
    val artBitmap = remember(context, artKey) {
        artKey?.let { AssetBitmapCache.load(context, it) }
    }

    Box(modifier = modifier.background(baseColor)) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val w = size.width
            val h = size.height
            if (w <= 0f || h <= 0f) return@Canvas

            if (artBitmap != null) {
                val artAlpha = if (isDark) 0.36f else 0.96f
                val fullPageH = w * (4f / 3f)
                if (h <= fullPageH * 1.08f) {
                    drawImage(
                        image = artBitmap,
                        dstSize = IntSize(w.roundToInt(), h.roundToInt()),
                        alpha = artAlpha
                    )
                } else {
                    val srcW = artBitmap.width
                    val srcH = artBitmap.height
                    val topSrcH = (srcH * 0.28f).roundToInt()
                    val midSrcH = (srcH * 0.44f).roundToInt()
                    val botSrcH = srcH - topSrcH - midSrcH

                    val topDstH = (fullPageH * 0.28f).roundToInt()
                    val botDstH = (fullPageH * 0.28f).roundToInt()
                    val midTileDstH = max(32, (fullPageH * 0.44f).roundToInt())

                    drawImage(
                        image = artBitmap,
                        srcOffset = IntOffset(0, 0),
                        srcSize = IntSize(srcW, topSrcH),
                        dstOffset = IntOffset(0, 0),
                        dstSize = IntSize(w.roundToInt(), topDstH),
                        alpha = artAlpha
                    )
                    var curY = topDstH
                    val midEnd = h.roundToInt() - botDstH
                    while (curY < midEnd) {
                        val sliceH = min(midTileDstH, midEnd - curY)
                        val ratio = sliceH.toFloat() / midTileDstH.toFloat()
                        drawImage(
                            image = artBitmap,
                            srcOffset = IntOffset(0, topSrcH),
                            srcSize = IntSize(srcW, max(1, (midSrcH * ratio).roundToInt())),
                            dstOffset = IntOffset(0, curY),
                            dstSize = IntSize(w.roundToInt(), sliceH),
                            alpha = artAlpha
                        )
                        curY += sliceH
                    }
                    drawImage(
                        image = artBitmap,
                        srcOffset = IntOffset(0, topSrcH + midSrcH),
                        srcSize = IntSize(srcW, botSrcH),
                        dstOffset = IntOffset(0, max(0, h.roundToInt() - botDstH)),
                        dstSize = IntSize(w.roundToInt(), botDstH),
                        alpha = artAlpha
                    )
                }
            }

            val lineColor = when (themeId) {
                "paper_sage_grid", "paper_botanical_herb", "paper_matcha_washi" ->
                    palette.waxSage.copy(alpha = 0.26f)
                "paper_polar_dots", "paper_glacier_lined" ->
                    palette.polar.copy(alpha = 0.18f)
                "paper_blush_floral" ->
                    palette.coral.copy(alpha = 0.22f)
                "paper_lavender_dream" ->
                    palette.lavender.copy(alpha = 0.22f)
                "paper_kraft" ->
                    palette.woodWalnut.copy(alpha = 0.18f)
                else ->
                    palette.stitchLine.copy(alpha = 0.38f)
            }

            when (themeId) {
                "paper_sage_grid", "paper_botanical_herb", "paper_matcha_washi" -> {
                    val step = (if (themeId == "paper_sage_grid") 28.dp else 26.dp).toPx()
                    val strokeW = 0.65.dp.toPx()
                    var x = step
                    while (x < w) {
                        drawLine(lineColor, Offset(x, 0f), Offset(x, h), strokeW)
                        x += step
                    }
                    var y = step
                    while (y < h) {
                        drawLine(lineColor, Offset(0f, y), Offset(w, y), strokeW)
                        y += step
                    }
                }
                "paper_kraft", "paper_oat_ruled", "paper_glacier_lined", "paper_lavender_dream", "paper_airmail_vintage" -> {
                    val step = 28.dp.toPx()
                    val strokeW = 0.65.dp.toPx()
                    val inset = if (themeId == "paper_airmail_vintage") min(22.dp.toPx(), w * 0.07f) else 0f
                    var y = step * 1.5f
                    while (y < h) {
                        drawLine(lineColor, Offset(inset, y), Offset(w - inset, y), strokeW)
                        y += step
                    }
                }
                "paper_music_manuscript" -> {
                    val groupStep = 52.dp.toPx()
                    val staffGap = 5.5.dp.toPx()
                    val strokeW = 0.55.dp.toPx()
                    var groupY = 36.dp.toPx()
                    while (groupY + staffGap * 4 < h) {
                        for (line in 0..4) {
                            val ly = groupY + line * staffGap
                            drawLine(lineColor, Offset(14.dp.toPx(), ly), Offset(w - 14.dp.toPx(), ly), strokeW)
                        }
                        groupY += groupStep
                    }
                }
                else -> {
                    val step = (if (themeId == "paper_honey_gingham") 24.dp else 22.dp).toPx()
                    val radius = (if (themeId == "paper_cream_default") 1.15.dp else 1.25.dp).toPx()
                    var y = step
                    while (y < h) {
                        var x = step
                        while (x < w) {
                            drawCircle(lineColor, radius = radius, center = Offset(x, y))
                            x += step
                        }
                        y += step
                    }
                }
            }
        }

        PaperGrainOverlay(
            opacity = if (themeId == "paper_kraft") 0.08f else 0.05f,
            modifier = Modifier.matchParentSize()
        )
        content()
    }
}

class DeckledPaperShape(
    private val seed: Int = 7,
    private val amplitudeDp: Float = 1.9f,
    private val segmentDp: Float = 13f
) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val amp = with(density) { amplitudeDp.dp.toPx() }
        val seg = with(density) { segmentDp.dp.toPx() }.coerceAtLeast(6f)
        val path = buildDeckledPath(size.width, size.height, amp, seg, seed)
        return Outline.Generic(path)
    }

    companion object {
        fun buildDeckledPath(w: Float, h: Float, amp: Float, seg: Float, seed: Int): Path {
            val pts = ArrayList<Offset>()

            fun jitter(index: Int, edge: Int, factor: Float = 1f): Float {
                val phase = (index + 1) * 37.0 + edge * 131.0 + seed * 19.0
                val wave = sin(phase * 0.73) * 0.62 + cos(phase * 1.41) * 0.38
                return (wave * amp * factor).toFloat()
            }

            val topSteps = max(2, ceil(w / seg).toInt())
            for (i in 0..topSteps) {
                val u = i.toFloat() / topSteps
                val atten = if (i == 0 || i == topSteps) 0.35f else 1f
                pts += Offset(u * w, amp + jitter(i, 0, atten))
            }
            val rightSteps = max(2, ceil(h / seg).toInt())
            for (i in 1..rightSteps) {
                val u = i.toFloat() / rightSteps
                val atten = if (i == rightSteps) 0.35f else 1f
                pts += Offset(w - amp + jitter(i, 1, atten), u * h)
            }
            for (i in 1..topSteps) {
                val u = 1f - i.toFloat() / topSteps
                val atten = if (i == topSteps) 0.35f else 1f
                pts += Offset(u * w, h - amp + jitter(i, 2, atten))
            }
            for (i in 1 until rightSteps) {
                val u = 1f - i.toFloat() / rightSteps
                pts += Offset(amp + jitter(i, 3, 1f), u * h)
            }

            val path = Path()
            if (pts.size < 3) {
                path.moveTo(0f, 0f)
                path.lineTo(w, 0f)
                path.lineTo(w, h)
                path.lineTo(0f, h)
                path.close()
                return path
            }
            val firstMid = Offset((pts.last().x + pts[0].x) * 0.5f, (pts.last().y + pts[0].y) * 0.5f)
            path.moveTo(firstMid.x, firstMid.y)
            for (i in pts.indices) {
                val cur = pts[i]
                val next = pts[(i + 1) % pts.size]
                val mid = Offset((cur.x + next.x) * 0.5f, (cur.y + next.y) * 0.5f)
                path.quadraticTo(cur.x, cur.y, mid.x, mid.y)
            }
            path.close()
            return path
        }
    }
}

@Composable
fun DeckledPaperCard(
    modifier: Modifier = Modifier,
    seed: Int = 7,
    containerColor: Color = Palette.current.paperCream,
    contentPadding: PaddingValues = PaddingValues(18.dp),
    content: @Composable BoxScope.() -> Unit
) {
    val colors = Palette.current
    val shape = remember(seed) { DeckledPaperShape(seed = seed) }

    Box(
        modifier = modifier
            .shadow(
                elevation = 5.dp,
                shape = shape,
                ambientColor = colors.shadow.copy(alpha = 0.25f),
                spotColor = colors.shadow.copy(alpha = 0.25f)
            )
            .clip(shape)
            .background(containerColor)
            .border(BorderStroke(0.85.dp, colors.stitchLine.copy(alpha = 0.45f)), shape)
    ) {
        PaperGrainOverlay(opacity = 0.05f, modifier = Modifier.matchParentSize())
        Box(modifier = Modifier.padding(contentPadding)) {
            content()
        }
    }
}

enum class WashiTapeStyle {
    SAGE_GRID,
    LAVENDER,
    BUTTER,
    CORAL,
    WOOD
}

class TornTapeShape(
    private val toothWidthDp: Float = 4.5f
) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val tw = with(density) { toothWidthDp.dp.toPx() }
        val teeth = max(3, (size.height / with(density) { 6.dp.toPx() }).toInt())
        val stepY = size.height / teeth
        val path = Path().apply {
            moveTo(0f, 0f)
            lineTo(size.width, 0f)
            for (i in 0 until teeth) {
                val yMid = (i + 0.5f) * stepY
                val yNext = (i + 1f) * stepY
                lineTo(size.width - tw, yMid)
                lineTo(size.width, yNext)
            }
            lineTo(0f, size.height)
            for (i in teeth - 1 downTo 0) {
                val yMid = (i + 0.5f) * stepY
                val yPrev = i * stepY
                lineTo(tw, yMid)
                lineTo(0f, yPrev)
            }
            close()
        }
        return Outline.Generic(path)
    }
}

@Composable
fun WashiTapeStrip(
    style: WashiTapeStyle = WashiTapeStyle.SAGE_GRID,
    width: Dp = 82.dp,
    height: Dp = 20.dp,
    rotationDegrees: Float = 0f,
    label: String? = null,
    alphaOverride: Float? = null,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val shape = remember { TornTapeShape() }
    val (fill, defaultAlpha) = when (style) {
        WashiTapeStyle.SAGE_GRID -> colors.waxSage to 0.68f
        WashiTapeStyle.LAVENDER -> colors.lavender to 0.60f
        WashiTapeStyle.BUTTER -> colors.cottageGlow to 0.82f
        WashiTapeStyle.CORAL -> colors.coral to 0.58f
        WashiTapeStyle.WOOD -> colors.woodWarm to 0.72f
    }
    val effectiveAlpha = alphaOverride ?: defaultAlpha

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = width, height = height)
            .graphicsLayer { rotationZ = rotationDegrees }
            .shadow(2.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(shape)
            .background(fill.copy(alpha = effectiveAlpha))
            .border(0.6.dp, colors.stickerWhite.copy(alpha = 0.35f), shape)
            .drawBehind {
                val stripeColor = colors.stickerWhite.copy(alpha = 0.22f)
                when (style) {
                    WashiTapeStyle.SAGE_GRID -> {
                        val step = 8.dp.toPx()
                        var x = step
                        while (x < size.width) {
                            drawLine(stripeColor, Offset(x, 0f), Offset(x, size.height), 0.7.dp.toPx())
                            x += step
                        }
                        var y = step
                        while (y < size.height) {
                            drawLine(stripeColor, Offset(0f, y), Offset(size.width, y), 0.7.dp.toPx())
                            y += step
                        }
                    }
                    WashiTapeStyle.LAVENDER, WashiTapeStyle.CORAL -> {
                        val step = 9.dp.toPx()
                        var x = -size.height
                        while (x < size.width) {
                            drawLine(stripeColor, Offset(x, size.height), Offset(x + size.height, 0f), 0.8.dp.toPx())
                            x += step
                        }
                    }
                    WashiTapeStyle.BUTTER, WashiTapeStyle.WOOD -> {
                        val step = 5.dp.toPx()
                        var y = step
                        while (y < size.height) {
                            drawLine(stripeColor, Offset(0f, y), Offset(size.width, y), 0.7.dp.toPx())
                            y += step
                        }
                    }
                }
            }
    ) {
        if (!label.isNullOrBlank()) {
            Text(
                text = label,
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 8.dp)
            )
        }
    }
}

data class WashiSegmentItem<T>(
    val value: T,
    val title: String,
    val tapeStyle: WashiTapeStyle = WashiTapeStyle.LAVENDER,
    val badgeDot: Boolean = false
)

enum class WashiSegmentBarStyle {
    WASHI_TAPE,
    WOOD_TAG,
    PAPER_PILL
}

@Composable
fun <T> WashiSegmentBar(
    selection: T,
    items: List<WashiSegmentItem<T>>,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    style: WashiSegmentBarStyle = WashiSegmentBarStyle.WASHI_TAPE
) {
    val context = LocalContext.current
    val colors = Palette.current
    val quiet = LocalQuietMode.current

    when (style) {
        WashiSegmentBarStyle.WASHI_TAPE -> {
            val cycle = listOf(
                WashiTapeStyle.LAVENDER,
                WashiTapeStyle.BUTTER,
                WashiTapeStyle.SAGE_GRID,
                WashiTapeStyle.CORAL
            )
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = modifier.fillMaxWidth()
            ) {
                items.forEachIndexed { index, item ->
                    val isSelected = item.value == selection
                    val tapeStyle = item.tapeStyle.takeIf { it != WashiTapeStyle.LAVENDER || index == 0 }
                        ?: cycle[index % cycle.size]
                    val scale by animateFloatAsState(
                        targetValue = if (isSelected) 1.03f else 0.98f,
                        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
                        label = "tapeSegScale"
                    )
                    val rot = if (isSelected) 0f else if (index % 2 == 0) -0.8f else 0.8f

                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .weight(1f)
                            .defaultMinSize(minHeight = 44.dp)
                            .graphicsLayer {
                                scaleX = scale
                                scaleY = scale
                                rotationZ = rot
                                translationY = if (isSelected) -3f else 0f
                            }
                            .clickable {
                                PeelHaptics.selection(context)
                                onSelect(item.value)
                            }
                    ) {
                        WashiTapeStrip(
                            style = tapeStyle,
                            width = 220.dp,
                            height = 36.dp,
                            label = item.title,
                            alphaOverride = if (isSelected) 0.92f else 0.45f,
                            modifier = Modifier.fillMaxWidth()
                        )
                        if (isSelected) {
                            Box(
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .padding(bottom = 6.dp)
                                    .size(width = 24.dp, height = 2.2.dp)
                                    .clip(CircleShape)
                                    .background(colors.ink.copy(alpha = 0.65f))
                            )
                        }
                    }
                }
            }
        }

        WashiSegmentBarStyle.WOOD_TAG -> {
            val itemWeights = remember(items) {
                items.map { item ->
                    val units = item.title.sumOf { ch -> if (ch.code > 0x2E7F) 1.0 else 0.56 }.toFloat()
                    max(1.8f, units)
                }
            }
            val fitsSingleRow = remember(itemWeights, items.size) {
                items.size <= 6 && itemWeights.sum() <= 24.5f
            }

            if (fitsSingleRow) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                    modifier = modifier
                        .fillMaxWidth()
                        .padding(vertical = 2.dp)
                ) {
                    items.forEachIndexed { index, item ->
                        val isSelected = item.value == selection
                        WoodTagSegmentButton(
                            item = item,
                            isSelected = isSelected,
                            compactFit = true,
                            onClick = {
                                PeelHaptics.selection(context)
                                onSelect(item.value)
                            },
                            modifier = Modifier.weight(itemWeights[index])
                        )
                    }
                }
            } else {
                val woodScrollState = rememberScrollState()
                val selectedIndex = remember(items, selection) {
                    items.indexOfFirst { it.value == selection }
                }
                LaunchedEffect(selectedIndex, items.size, woodScrollState.maxValue) {
                    if (selectedIndex >= 0 && items.size > 1 && woodScrollState.maxValue > 0) {
                        val target = ((selectedIndex.toFloat() / (items.size - 1).toFloat()) * woodScrollState.maxValue)
                            .toInt()
                            .coerceIn(0, woodScrollState.maxValue)
                        woodScrollState.animateScrollTo(target)
                    }
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = modifier
                        .fillMaxWidth()
                        .horizontalScroll(woodScrollState)
                        .padding(vertical = 2.dp)
                ) {
                    items.forEach { item ->
                        val isSelected = item.value == selection
                        WoodTagSegmentButton(
                            item = item,
                            isSelected = isSelected,
                            compactFit = false,
                            onClick = {
                                PeelHaptics.selection(context)
                                onSelect(item.value)
                            }
                        )
                    }
                }
            }
        }

        WashiSegmentBarStyle.PAPER_PILL -> {
            Row(
                modifier = modifier
                    .clip(CircleShape)
                    .background(colors.elevated)
                    .border(0.8.dp, colors.line.copy(alpha = 0.8f), CircleShape)
                    .padding(3.dp)
            ) {
                items.forEach { item ->
                    val isSelected = item.value == selection
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .weight(1f)
                            .defaultMinSize(minHeight = 38.dp)
                            .then(
                                if (isSelected) {
                                    Modifier
                                        .shadow(2.dp, CircleShape)
                                        .clip(CircleShape)
                                        .background(colors.paperCream)
                                        .border(0.8.dp, colors.stitchLine.copy(alpha = 0.5f), CircleShape)
                                } else {
                                    Modifier.clip(CircleShape)
                                }
                            )
                            .clickable {
                                PeelHaptics.selection(context)
                                onSelect(item.value)
                            }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    ) {
                        Text(
                            text = item.title,
                            style = PeelTypography.body(
                                sizeSp = 13.5f,
                                weight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium
                            ),
                            color = if (isSelected) colors.ink else colors.inkSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

enum class StitchedPillRole {
    PRIMARY,
    SAGE,
    WARM,
    CREAM,
    DANGER
}

@Composable
private fun <T> WoodTagSegmentButton(
    item: WashiSegmentItem<T>,
    isSelected: Boolean,
    compactFit: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val tagShape = RoundedCornerShape(
        topStart = 8.dp,
        bottomStart = 8.dp,
        topEnd = if (isSelected) 13.dp else 8.dp,
        bottomEnd = if (isSelected) 13.dp else 8.dp
    )
    val horizontalPadding = if (compactFit) 5.dp else 13.dp
    val fontSizeSp = if (compactFit) {
        if (isSelected) 12.5f else 12f
    } else {
        if (isSelected) 14f else 13.5f
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = modifier
            .defaultMinSize(minHeight = 48.dp)
            .clickable(onClick = onClick)
    ) {
        Canvas(modifier = Modifier.size(width = if (compactFit) 22.dp else 28.dp, height = 9.dp)) {
            val p = Path().apply {
                moveTo(size.width * 0.2f, size.height)
                lineTo(size.width * 0.5f, 0f)
                lineTo(size.width * 0.8f, size.height)
            }
            drawPath(
                path = p,
                color = colors.woodDark.copy(alpha = 0.65f),
                style = Stroke(width = 1.3.dp.toPx(), cap = StrokeCap.Round)
            )
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(if (compactFit) 3.dp else 5.dp, Alignment.CenterHorizontally),
            modifier = Modifier
                .then(if (compactFit) Modifier.fillMaxWidth() else Modifier)
                .shadow(if (isSelected) 4.dp else 1.5.dp, tagShape)
                .clip(tagShape)
                .background(if (isSelected) colors.paperCream else colors.woodWarm)
                .border(
                    width = if (isSelected) 1.5.dp else 1.1.dp,
                    color = if (isSelected) colors.lavender.copy(alpha = 0.8f) else colors.woodDark.copy(alpha = 0.55f),
                    shape = tagShape
                )
                .padding(horizontal = horizontalPadding, vertical = 7.5.dp)
        ) {
            Text(
                text = item.title,
                style = PeelTypography.body(
                    sizeSp = fontSizeSp,
                    weight = if (isSelected) FontWeight.Bold else FontWeight.SemiBold
                ),
                color = colors.ink,
                maxLines = 1,
                softWrap = false
            )
            if (item.badgeDot) {
                Box(
                    modifier = Modifier
                        .size(if (compactFit) 6.dp else 7.dp)
                        .clip(CircleShape)
                        .background(colors.coral)
                )
            } else if (isSelected) {
                Box(
                    modifier = Modifier
                        .size(if (compactFit) 5.5.dp else 6.dp)
                        .border(1.2.dp, colors.lavender, CircleShape)
                )
            }
        }
    }
}

@Composable
fun StitchedPillButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    role: StitchedPillRole = StitchedPillRole.PRIMARY,
    compact: Boolean = false,
    fullWidth: Boolean = false,
    enabled: Boolean = true,
    leadingSticker: String? = null,
    trailingSticker: String? = null
) {
    val context = LocalContext.current
    val colors = Palette.current
    val quiet = LocalQuietMode.current
    var pressed by remember { mutableStateOf(false) }

    val bg = when (role) {
        StitchedPillRole.PRIMARY -> colors.buttonPrimary
        StitchedPillRole.SAGE -> colors.buttonSage
        StitchedPillRole.WARM -> colors.woodWarm
        StitchedPillRole.CREAM -> colors.paperCream
        StitchedPillRole.DANGER -> colors.buttonDanger
    }
    val fg = when (role) {
        StitchedPillRole.PRIMARY, StitchedPillRole.SAGE, StitchedPillRole.DANGER -> colors.stickerWhite
        StitchedPillRole.WARM, StitchedPillRole.CREAM -> colors.ink
    }
    val stitchColor = when (role) {
        StitchedPillRole.PRIMARY, StitchedPillRole.SAGE, StitchedPillRole.DANGER ->
            colors.stickerWhite.copy(alpha = 0.65f)
        StitchedPillRole.WARM -> colors.woodDark.copy(alpha = 0.55f)
        StitchedPillRole.CREAM -> colors.stitchLine
    }
    val outerBorder = if (role == StitchedPillRole.CREAM) {
        colors.stitchLine.copy(alpha = 0.65f)
    } else {
        colors.ink.copy(alpha = 0.12f)
    }

    val scale by animateFloatAsState(
        targetValue = if (pressed && enabled) 0.96f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "stitchedBtnScale"
    )

    val hPad = if (compact) 13.dp else 20.dp
    val vPad = if (compact) 9.dp else 11.dp
    val fontSize = if (compact) 14.5f else 16.5f

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .then(if (fullWidth) Modifier.fillMaxWidth() else Modifier)
            .defaultMinSize(minHeight = 44.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                translationY = if (pressed && enabled) 3f else 0f
                alpha = if (enabled) 1f else 0.5f
            }
            .shadow(
                elevation = if (pressed) 1.5.dp else 4.dp,
                shape = CircleShape,
                ambientColor = colors.shadow,
                spotColor = colors.shadow
            )
            .clip(CircleShape)
            .background(bg)
            .border(0.85.dp, outerBorder, CircleShape)
            .drawWithContent {
                drawContent()
                val inset = 3.5.dp.toPx()
                val innerW = max(1f, size.width - inset * 2f)
                val innerH = max(1f, size.height - inset * 2f)
                val r = innerH * 0.5f
                drawRoundRect(
                    color = stitchColor,
                    topLeft = Offset(inset, inset),
                    size = Size(innerW, innerH),
                    cornerRadius = CornerRadius(r, r),
                    style = Stroke(
                        width = 1.15.dp.toPx(),
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.5.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            .pointerInput(enabled, onClick) {
                if (!enabled) return@pointerInput
                detectTapGestures(
                    onPress = {
                        pressed = true
                        PeelHaptics.soft(context)
                        tryAwaitRelease()
                        pressed = false
                    },
                    onTap = { onClick() }
                )
            }
            .semantics(mergeDescendants = true) {
                this.role = Role.Button
                if (enabled) {
                    onClick {
                        onClick()
                        true
                    }
                }
            }
            .padding(horizontal = hPad, vertical = vPad)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            if (!leadingSticker.isNullOrBlank()) {
                StickerArtwork(assetKey = leadingSticker, size = 20.dp)
            }
            Text(
                text = text,
                style = PeelTypography.body(sizeSp = fontSize, weight = FontWeight.SemiBold),
                color = fg,
                textAlign = TextAlign.Center,
                maxLines = if (compact && !fullWidth) 1 else 2,
                overflow = TextOverflow.Ellipsis,
                modifier = if (fullWidth) Modifier.weight(1f, fill = false) else Modifier
            )
            if (!trailingSticker.isNullOrBlank()) {
                StickerArtwork(assetKey = trailingSticker, size = 20.dp)
            }
        }
    }
}

@Composable
fun FishChip(
    amount: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val flight = LocalFlightController.current

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .flightAnchor(FlightAnchorID.FISH_CHIP, flight)
            .clickable {
                PeelHaptics.selection(context)
                onClick()
            }
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier
                .height(36.dp)
                .clip(CircleShape)
                .background(colors.paperCream)
                .border(1.dp, colors.stitchLine.copy(alpha = 0.7f), CircleShape)
                .padding(horizontal = 10.dp)
        ) {
            StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 22.dp)
            Text(
                text = amount.toString(),
                style = PeelTypography.fishDigits,
                color = colors.ink
            )
        }
    }
}

@Composable
fun WaxSealBadge(
    text: String,
    size: Dp = 80.dp,
    rotationDegrees: Float = 6f,
    tint: Color = Palette.current.waxSage,
    useCustomTintOnly: Boolean = false,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val sealBitmap = remember(context, useCustomTintOnly) {
        if (useCustomTintOnly) null else AssetBitmapCache.load(context, "obj_wax_seal")
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(size)
            .graphicsLayer { rotationZ = rotationDegrees }
    ) {
        if (sealBitmap != null) {
            StickerArtwork(assetKey = "obj_wax_seal", size = size)
        } else {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val cx = this.size.width * 0.5f
                val cy = this.size.height * 0.5f
                val baseR = this.size.minDimension * 0.455f
                val lobes = 12
                val path = Path()
                val samples = 72
                for (i in 0..samples) {
                    val angle = (i.toDouble() / samples) * 2.0 * PI
                    val r = baseR * (1f + 0.055f * sin((angle * lobes).toFloat()))
                    val px = cx + (cos(angle) * r).toFloat()
                    val py = cy + (sin(angle) * r).toFloat()
                    if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
                }
                path.close()
                drawPath(path = path, color = tint)
                drawCircle(
                    color = colors.stickerWhite.copy(alpha = 0.28f),
                    radius = baseR * 0.72f,
                    center = Offset(cx, cy),
                    style = Stroke(width = 1.4.dp.toPx())
                )
            }
        }
        Text(
            text = text,
            style = PeelTypography.handwritten(
                sizeSp = max(11f, size.value * 0.185f),
                fallbackWeight = FontWeight.Bold
            ),
            color = colors.stickerWhite,
            textAlign = TextAlign.Center,
            maxLines = 2,
            modifier = Modifier.padding(horizontal = 8.dp)
        )
    }
}

@Composable
fun EmptyStage(
    stickerKey: String,
    title: String,
    body: String? = null,
    actionTitle: String? = null,
    onAction: (() -> Unit)? = null,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 20.dp, vertical = 16.dp)
    ) {
        StickerArtwork(
            assetKey = stickerKey,
            size = 102.dp,
            modifier = Modifier.graphicsLayer { rotationZ = -2f }
        )
        Text(
            text = title,
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            textAlign = TextAlign.Center
        )
        if (!body.isNullOrBlank() && body != title) {
            Text(
                text = body,
                style = PeelTypography.body(sizeSp = 15f),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center
            )
        }
        if (!actionTitle.isNullOrBlank() && onAction != null) {
            StitchedPillButton(
                text = actionTitle,
                onClick = onAction,
                role = StitchedPillRole.PRIMARY
            )
        }
    }
}

data class AppToastData(
    val id: String = UUID.randomUUID().toString(),
    val message: String,
    val stickerAsset: String? = null,
    val actionLabel: String? = null,
    val durationMillis: Long = if (actionLabel != null) 3800L else 2200L,
    val onAction: (() -> Unit)? = null
)

@Composable
fun AppToastBanner(
    toast: AppToastData?,
    onDismiss: () -> Unit,
    onTriggerAction: (AppToastData) -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current

    AnimatedVisibility(
        visible = toast != null,
        enter = slideInVertically(initialOffsetY = { -it }) + fadeIn(),
        exit = slideOutVertically(targetOffsetY = { -it }) + fadeOut(),
        modifier = modifier.padding(horizontal = 16.dp, vertical = 8.dp)
    ) {
        val current = toast ?: return@AnimatedVisibility
        Surface(
                shape = CircleShape,
                color = colors.paperCream,
                border = BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)),
                shadowElevation = 6.dp,
                modifier = Modifier
                    .defaultMinSize(minHeight = 44.dp)
                    .pointerInput(current.id) {
                        var dragDy = 0f
                        detectVerticalDragGestures(
                            onVerticalDrag = { _, amount -> dragDy += amount },
                            onDragEnd = {
                                if (dragDy < -18f) onDismiss()
                            }
                        )
                    }
                    .then(
                        if (current.actionLabel != null && current.onAction != null) {
                            Modifier.clickable {
                                PeelHaptics.selection(context)
                                onTriggerAction(current)
                            }
                        } else {
                            Modifier
                        }
                    )
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(
                        start = if (current.stickerAsset != null) 11.dp else 16.dp,
                        end = 15.dp,
                        top = 8.dp,
                        bottom = 8.dp
                    )
                ) {
                    if (!current.stickerAsset.isNullOrBlank()) {
                        StickerArtwork(
                            assetKey = current.stickerAsset,
                            size = 26.dp,
                            modifier = Modifier.graphicsLayer { rotationZ = -4f }
                        )
                    }
                    Text(
                        text = current.message,
                        style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    if (!current.actionLabel.isNullOrBlank()) {
                        Spacer(
                            modifier = Modifier
                                .width(1.dp)
                                .height(16.dp)
                                .background(colors.stitchLine.copy(alpha = 0.6f))
                        )
                        Text(
                            text = current.actionLabel,
                            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.Bold),
                            color = colors.lavender,
                            maxLines = 1
                        )
                        Icon(
                            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                            contentDescription = null,
                            tint = colors.lavender,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }
    }
}
