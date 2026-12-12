package com.peelpage.penguinjournal.feature.penguin

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import com.peelpage.penguinjournal.core.domain.world.RoomWeather
import com.peelpage.penguinjournal.core.domain.world.WorldAtmosphere
import kotlinx.coroutines.isActive
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

internal object CottageArchWindowPaneShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = size.width
        val h = size.height
        val path = Path().apply {
            moveTo(w * 0.115f, h * 0.845f)
            lineTo(w * 0.115f, h * 0.39f)
            cubicTo(
                w * 0.115f, h * 0.18f,
                w * 0.27f, h * 0.07f,
                w * 0.465f, h * 0.07f
            )
            cubicTo(
                w * 0.67f, h * 0.07f,
                w * 0.815f, h * 0.165f,
                w * 0.815f, h * 0.35f
            )
            lineTo(w * 0.815f, h * 0.73f)
            close()
        }
        return Outline.Generic(path)
    }
}

@Composable
internal fun CottageStainedGlassArchOverlay(modifier: Modifier = Modifier) {
    val colors = Palette.current
    Canvas(modifier = modifier.fillMaxSize()) {
        val w = size.width
        val h = size.height
        val archBottom = h * 0.38f
        val cx = w * 0.465f
        val cy = h * 0.24f
        val leadColor = Color(0xFF47362B).copy(alpha = 0.76f)

        val panels = listOf(
            Triple(colors.polar.copy(alpha = 0.54f), Offset(w * 0.10f, archBottom), Offset(w * 0.16f, h * 0.16f)),
            Triple(colors.cottageGlow.copy(alpha = 0.56f), Offset(w * 0.16f, h * 0.16f), Offset(w * 0.45f, h * 0.05f)),
            Triple(colors.lavender.copy(alpha = 0.54f), Offset(w * 0.45f, h * 0.05f), Offset(w * 0.68f, h * 0.14f)),
            Triple(colors.coral.copy(alpha = 0.50f), Offset(w * 0.68f, h * 0.14f), Offset(w * 0.83f, archBottom))
        )
        for ((tint, p1, p2) in panels) {
            val tri = Path().apply {
                moveTo(cx, cy)
                lineTo(p1.x, p1.y)
                lineTo(p2.x, p2.y)
                close()
            }
            drawPath(path = tri, color = tint, style = Fill)
            drawPath(path = tri, color = leadColor, style = Stroke(width = 1.3.dp.toPx()))
        }

        val lowerPanes = listOf(
            colors.lavender.copy(alpha = 0.28f) to Rect(w * 0.11f, archBottom, w * 0.29f, archBottom + h * 0.22f),
            colors.cottageGlow.copy(alpha = 0.24f) to Rect(w * 0.29f, archBottom, w * 0.47f, archBottom + h * 0.22f),
            colors.sage.copy(alpha = 0.26f) to Rect(w * 0.11f, archBottom + h * 0.22f, w * 0.29f, archBottom + h * 0.46f),
            colors.polar.copy(alpha = 0.26f) to Rect(w * 0.47f, archBottom + h * 0.18f, w * 0.81f, archBottom + h * 0.42f),
            colors.coral.copy(alpha = 0.24f) to Rect(w * 0.63f, archBottom, w * 0.83f, archBottom + h * 0.20f)
        )
        for ((tint, rect) in lowerPanes) {
            drawRect(color = tint, topLeft = rect.topLeft, size = rect.size)
            drawRect(
                color = leadColor.copy(alpha = 0.55f),
                topLeft = rect.topLeft,
                size = rect.size,
                style = Stroke(width = 1.dp.toPx())
            )
        }

        val bar = Path().apply {
            moveTo(w * 0.10f, archBottom)
            quadraticTo(cx, archBottom - h * 0.04f, w * 0.83f, archBottom - h * 0.03f)
        }
        drawPath(path = bar, color = leadColor, style = Stroke(width = 1.6.dp.toPx()))

        val moonDiameter = w * 0.17f
        val moonTopLeft = Offset(cx - moonDiameter * 0.5f, cy - moonDiameter * 0.5f)
        drawOval(
            color = colors.cottageGlow.copy(alpha = 0.88f),
            topLeft = moonTopLeft,
            size = Size(moonDiameter, moonDiameter)
        )
        drawOval(
            color = leadColor,
            topLeft = moonTopLeft,
            size = Size(moonDiameter, moonDiameter),
            style = Stroke(width = 1.4.dp.toPx())
        )
    }
}

@Composable
internal fun CottageWindowSkyView(
    atmosphere: WorldAtmosphere,
    animated: Boolean,
    showExtraAurora: Boolean = false,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    var timeSec by remember { mutableDoubleStateOf(12.4) }

    LaunchedEffect(animated) {
        if (!animated) return@LaunchedEffect
        var lastNanos = 0L
        while (isActive) {
            withFrameNanos { nanos ->
                if (lastNanos != 0L) {
                    val dt = ((nanos - lastNanos) / 1_000_000_000.0).coerceIn(0.0, 0.05)
                    timeSec += dt
                }
                lastNanos = nanos
            }
        }
    }

    val showsAurora = shouldShowAurora(colors.isDark, showExtraAurora, atmosphere)
    val showsStars = shouldShowStars(colors.isDark, showsAurora, atmosphere)
    val showsSunbeams = !showsAurora &&
        (atmosphere.dayPhase == DayPhase.MORNING ||
            atmosphere.dayPhase == DayPhase.AFTERNOON ||
            atmosphere.weather == RoomWeather.SUNBEAMS)
    val skyColors = resolveSkyGradient(colors, atmosphere.dayPhase)

    Canvas(modifier = modifier.fillMaxSize()) {
        if (size.width <= 2f || size.height <= 2f) return@Canvas

        drawRect(
            brush = Brush.verticalGradient(skyColors),
            size = size
        )
        if (showsAurora) {
            drawAuroraRibbons(colors, timeSec)
        }
        if (showsSunbeams) {
            drawSunbeams(colors, timeSec)
        }
        if (showsStars) {
            drawStars(colors, timeSec, extraSparkles = atmosphere.weather == RoomWeather.SPARKLES)
        }
        drawSnowfall(colors, timeSec, heavySnow = atmosphere.weather == RoomWeather.SNOW)
        drawWindowSillSnowDrift(colors)
    }
}

private fun shouldShowAurora(
    isDark: Boolean,
    showExtraAurora: Boolean,
    atmosphere: WorldAtmosphere
): Boolean {
    if (showExtraAurora || isDark) return true
    if (atmosphere.weather == RoomWeather.AURORA) return true
    return atmosphere.dayPhase == DayPhase.NIGHT || atmosphere.dayPhase == DayPhase.EVENING
}

private fun shouldShowStars(
    isDark: Boolean,
    showsAurora: Boolean,
    atmosphere: WorldAtmosphere
): Boolean {
    if (isDark || showsAurora || atmosphere.weather == RoomWeather.SPARKLES) return true
    return atmosphere.dayPhase == DayPhase.NIGHT ||
        atmosphere.dayPhase == DayPhase.EVENING ||
        atmosphere.dayPhase == DayPhase.DAWN
}

private fun resolveSkyGradient(colors: PeelColors, phase: DayPhase): List<Color> {
    if (colors.isDark) {
        return listOf(Color(0xFF121A33), Color(0xFF29264D), Color(0xFF1F3D57))
    }
    return when (phase) {
        DayPhase.DAWN -> listOf(
            colors.lavender.copy(alpha = 0.85f),
            colors.coral.copy(alpha = 0.55f),
            colors.cottageGlow.copy(alpha = 0.75f)
        )
        DayPhase.MORNING, DayPhase.AFTERNOON -> listOf(
            colors.polar.copy(alpha = 0.88f),
            colors.glacierSoft,
            colors.paperCream
        )
        DayPhase.EVENING -> listOf(
            colors.ink.copy(alpha = 0.82f),
            colors.lavender.copy(alpha = 0.82f),
            colors.polar.copy(alpha = 0.68f)
        )
        DayPhase.NIGHT -> listOf(
            colors.ink.copy(alpha = 0.96f),
            colors.lavender.copy(alpha = 0.84f),
            colors.polar.copy(alpha = 0.74f)
        )
    }
}

private data class AuroraRibbonSpec(
    val color: Color,
    val yBase: Float,
    val amp: Float,
    val phase: Double,
    val thicknessRatio: Float
)

private fun DrawScope.drawAuroraRibbons(colors: PeelColors, timeSec: Double) {
    val ribbons = listOf(
        AuroraRibbonSpec(colors.sage.copy(alpha = 0.54f), 0.34f, 0.085f, 0.0, 0.16f),
        AuroraRibbonSpec(colors.polar.copy(alpha = 0.48f), 0.44f, 0.09f, 1.8, 0.14f),
        AuroraRibbonSpec(colors.cottageGlow.copy(alpha = 0.28f), 0.31f, 0.065f, 0.6, 0.075f),
        AuroraRibbonSpec(colors.lavenderSoft.copy(alpha = 0.42f), 0.26f, 0.06f, 3.2, 0.12f)
    )
    val steps = 16
    for (ribbon in ribbons) {
        val path = Path()
        for (i in 0..steps) {
            val frac = i.toFloat() / steps.toFloat()
            val x = frac * size.width
            val wave1 = sin(frac.toDouble() * 4.2 + timeSec * 0.55 + ribbon.phase)
            val wave2 = cos(frac.toDouble() * 2.4 - timeSec * 0.35 + ribbon.phase * 0.7)
            val waveOffset = ((wave1 * 0.65 + wave2 * 0.35) * size.height * ribbon.amp).toFloat()
            val y = size.height * (ribbon.yBase - frac * 0.16f) + waveOffset
            if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        val coreThickness = size.height * ribbon.thicknessRatio
        drawPath(
            path = path,
            color = ribbon.color.copy(alpha = ribbon.color.alpha * 0.42f),
            style = Stroke(width = coreThickness * 1.75f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        )
        drawPath(
            path = path,
            color = ribbon.color,
            style = Stroke(width = coreThickness, cap = StrokeCap.Round, join = StrokeJoin.Round)
        )
    }
}

private fun DrawScope.drawSunbeams(colors: PeelColors, timeSec: Double) {
    val shimmer = (0.22 + 0.08 * sin(timeSec * 0.7)).toFloat().coerceIn(0.08f, 0.38f)
    for (i in 0 until 3) {
        val xStart = size.width * (0.18f + i * 0.26f)
        val beam = Path().apply {
            moveTo(xStart, 0f)
            lineTo(xStart + size.width * 0.16f, 0f)
            lineTo(xStart - size.width * 0.06f, size.height * 0.85f)
            lineTo(xStart - size.width * 0.20f, size.height * 0.85f)
            close()
        }
        drawPath(path = beam, color = colors.cottageGlow.copy(alpha = shimmer), style = Fill)
    }
}

private data class WindowStarSpec(
    val x: Float,
    val y: Float,
    val radiusDp: Float,
    val phase: Double,
    val isSparkle: Boolean
)

private val windowStars = listOf(
    WindowStarSpec(0.26f, 0.21f, 2.2f, 0.3, true),
    WindowStarSpec(0.62f, 0.16f, 1.9f, 1.7, true),
    WindowStarSpec(0.38f, 0.32f, 1.4f, 2.5, false),
    WindowStarSpec(0.72f, 0.34f, 1.6f, 0.9, false),
    WindowStarSpec(0.22f, 0.45f, 1.5f, 4.1, false),
    WindowStarSpec(0.56f, 0.48f, 2.0f, 3.0, true),
    WindowStarSpec(0.75f, 0.56f, 1.3f, 5.2, false)
)

private fun DrawScope.drawStars(colors: PeelColors, timeSec: Double, extraSparkles: Boolean) {
    for (star in windowStars) {
        val twinkle = (0.48 + 0.52 * (0.5 + 0.5 * sin(timeSec * 1.9 + star.phase))).toFloat()
        val cx = star.x * size.width
        val cy = star.y * size.height
        val r = star.radiusDp.dp.toPx()
        if (star.isSparkle || extraSparkles) {
            val sp = Path().apply {
                moveTo(cx, cy - r * 2.1f)
                quadraticTo(cx + r * 0.35f, cy - r * 0.35f, cx + r * 2.1f, cy)
                quadraticTo(cx + r * 0.35f, cy + r * 0.35f, cx, cy + r * 2.1f)
                quadraticTo(cx - r * 0.35f, cy + r * 0.35f, cx - r * 2.1f, cy)
                quadraticTo(cx - r * 0.35f, cy - r * 0.35f, cx, cy - r * 2.1f)
                close()
            }
            drawPath(path = sp, color = colors.cottageGlow.copy(alpha = twinkle), style = Fill)
        } else {
            drawCircle(
                color = colors.stickerWhite.copy(alpha = twinkle * 0.9f),
                radius = r,
                center = Offset(cx, cy)
            )
        }
    }
}

private fun DrawScope.drawSnowfall(colors: PeelColors, timeSec: Double, heavySnow: Boolean) {
    val count = if (heavySnow) 20 else 12
    for (i in 0 until count) {
        val seed = i.toDouble() * 1.6180339
        val speed = 0.055 + (i % 5).toDouble() * 0.018
        val rawY = (seed * 0.37 + timeSec * speed) % 1.0
        val yFrac = if (rawY < 0.0) rawY + 1.0 else rawY
        val sway = sin(timeSec * 0.9 + seed * 4.0) * 0.035
        val rawX = ((seed * 0.73) % 1.0 + sway + 1.0) % 1.0
        val radius = (if (i % 4 == 0) 2.4.dp else 1.5.dp).toPx()
        val cx = rawX.toFloat() * size.width
        val cy = yFrac.toFloat() * size.height * 0.85f
        drawCircle(
            color = colors.stickerWhite.copy(alpha = if (i % 4 == 0) 0.88f else 0.65f),
            radius = radius,
            center = Offset(cx, cy)
        )
    }
}

private fun DrawScope.drawWindowSillSnowDrift(colors: PeelColors) {
    val drift = Path().apply {
        moveTo(0f, size.height * 0.80f)
        quadraticTo(size.width * 0.26f, size.height * 0.73f, size.width * 0.52f, size.height * 0.74f)
        quadraticTo(size.width * 0.78f, size.height * 0.75f, size.width, size.height * 0.69f)
        lineTo(size.width, size.height)
        lineTo(0f, size.height)
        close()
    }
    val snowColor = if (colors.isDark) {
        Color(0xFFD6E3F5).copy(alpha = 0.78f)
    } else {
        colors.paperCream.copy(alpha = 0.92f)
    }
    drawPath(path = drift, color = snowColor, style = Fill)
}

internal class UnifiedPipBubbleShape(
    private val cornerRadiusDp: Dp = 16.dp,
    private val tailWidthDp: Dp = 16.dp,
    private val tailHeightDp: Dp = 12.dp,
    private val tailXFraction: Float = 0.52f
) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val cornerPx = with(density) { cornerRadiusDp.toPx() }
        val tailW = with(density) { tailWidthDp.toPx() }
        val tailH = with(density) { tailHeightDp.toPx() }
        val bodyMaxY = max(cornerPx * 2f, size.height - tailH)
        val r = min(cornerPx, min(size.width * 0.45f, bodyMaxY * 0.45f))
        val clampedFrac = tailXFraction.coerceIn(0.22f, 0.78f)
        val tailCenterX = size.width * clampedFrac
        val halfTail = min(tailW * 0.5f, max(4f, (size.width - r * 2f) * 0.35f))
        val tailLeftX = max(r + 2f, tailCenterX - halfTail)
        val tailRightX = min(size.width - r - 2f, tailCenterX + halfTail)
        val tipX = tailCenterX + 1.5f
        val tipY = size.height

        val path = Path().apply {
            moveTo(r, 0f)
            lineTo(size.width - r, 0f)
            arcTo(
                rect = Rect(size.width - r * 2f, 0f, size.width, r * 2f),
                startAngleDegrees = -90f,
                sweepAngleDegrees = 90f,
                forceMoveTo = false
            )
            lineTo(size.width, bodyMaxY - r)
            arcTo(
                rect = Rect(size.width - r * 2f, bodyMaxY - r * 2f, size.width, bodyMaxY),
                startAngleDegrees = 0f,
                sweepAngleDegrees = 90f,
                forceMoveTo = false
            )
            lineTo(tailRightX, bodyMaxY)
            quadraticTo(tailRightX - 2f, bodyMaxY + tailH * 0.58f, tipX, tipY)
            quadraticTo(tailLeftX + 2.5f, bodyMaxY + tailH * 0.52f, tailLeftX, bodyMaxY)
            lineTo(r, bodyMaxY)
            arcTo(
                rect = Rect(0f, bodyMaxY - r * 2f, r * 2f, bodyMaxY),
                startAngleDegrees = 90f,
                sweepAngleDegrees = 90f,
                forceMoveTo = false
            )
            lineTo(0f, r)
            arcTo(
                rect = Rect(0f, 0f, r * 2f, r * 2f),
                startAngleDegrees = 180f,
                sweepAngleDegrees = 90f,
                forceMoveTo = false
            )
            close()
        }
        return Outline.Generic(path)
    }
}

@Composable
internal fun CottagePipSpeechBubble(
    text: String,
    modifier: Modifier = Modifier,
    tailHorizontalFraction: Float = 0.52f
) {
    val colors = Palette.current
    val tailHeight = 12.dp
    val shape = remember(tailHorizontalFraction) {
        UnifiedPipBubbleShape(
            cornerRadiusDp = 16.dp,
            tailWidthDp = 16.dp,
            tailHeightDp = tailHeight,
            tailXFraction = tailHorizontalFraction
        )
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .shadow(5.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(shape)
            .background(colors.paperCream.copy(alpha = 0.96f))
            .border(1.15.dp, colors.ink.copy(alpha = 0.45f), shape)
            .padding(start = 14.dp, end = 14.dp, top = 8.dp, bottom = 8.dp + tailHeight)
    ) {
        Text(
            text = text,
            style = PeelTypography.bubbleText,
            color = colors.ink,
            textAlign = TextAlign.Center,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis
        )
    }
}
