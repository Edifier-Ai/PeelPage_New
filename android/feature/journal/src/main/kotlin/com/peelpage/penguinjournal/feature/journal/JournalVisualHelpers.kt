package com.peelpage.penguinjournal.feature.journal

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import com.peelpage.penguinjournal.core.domain.world.RoomWeather
import com.peelpage.penguinjournal.core.domain.world.WorldAtmosphere
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

internal object NotebookCoverPalette {
    data class CoverColorOption(val id: String, val tokenName: String)

    val colors: List<CoverColorOption> = listOf(
        CoverColorOption("sage", "sageSoft"),
        CoverColorOption("lavender", "lavenderSoft"),
        CoverColorOption("butter", "butterSoft"),
        CoverColorOption("glacier", "glacierSoft"),
        CoverColorOption("kraft", "paperKraft")
    )

    val stickers: List<String> = listOf(
        "stk_nav_journal",
        "stk_mood_happy",
        "stk_mood_cozy",
        "stk_mood_coffee",
        "stk_mood_star",
        "stk_mood_cocoa",
        "stk_penguin_idle",
        "stk_penguin_reading"
    )

    fun colorTokenName(token: String): String =
        colors.firstOrNull { it.id == token }?.tokenName ?: "sageSoft"

    fun resolvedBadgeKey(rawKey: String): String =
        if (rawKey.isBlank() || rawKey == "stk_folder_default") "stk_nav_journal" else rawKey
}

@Composable
internal fun HandDrawnCoralCircle(
    size: Dp = 40.dp,
    strokeColor: Color = Palette.current.coral,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val cx = this.size.width * 0.5f
        val cy = this.size.height * 0.5f
        val rx = this.size.width * 0.45f
        val ry = this.size.height * 0.44f
        val path = Path()
        val steps = 36
        for (i in 0..steps) {
            val t = (i.toDouble() / steps) * (2.0 * PI * 1.06) - 0.35
            val wobble = 1.0 + 0.032 * sin(t * 3.0) + 0.018 * cos(t * 5.0)
            val px = cx + (cos(t) * rx * wobble).toFloat()
            val py = cy + (sin(t) * ry * wobble).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        drawPath(
            path = path,
            color = strokeColor,
            style = Stroke(
                width = 2.dp.toPx(),
                cap = StrokeCap.Round,
                join = StrokeJoin.Round
            )
        )
    }
}

@Composable
internal fun CottagePeekNook(
    atmosphere: WorldAtmosphere,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val wallBmp = remember(context) { AssetBitmapCache.load(context, "scene_wall_wood") }
    val winBmp = remember(context) { AssetBitmapCache.load(context, "scene_window_arch") }
    val lampBmp = remember(context) { AssetBitmapCache.load(context, "scene_lamp_mushroom") }

    Box(
        contentAlignment = Alignment.BottomStart,
        modifier = modifier
            .width(82.dp)
            .fillMaxHeight()
    ) {
        if (wallBmp != null) {
            Image(
                bitmap = wallBmp,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                colorFilter = if (colors.isDark) {
                    ColorFilter.tint(Color(0xFFB89E85), BlendMode.Modulate)
                } else {
                    null
                },
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                    .drawWithContent {
                        drawContent()
                        drawRect(
                            brush = Brush.horizontalGradient(
                                0.0f to Color.Transparent,
                                0.38f to Color.Black.copy(alpha = 0.68f),
                                0.72f to Color.Black
                            ),
                            blendMode = BlendMode.DstIn
                        )
                    }
            )
        }

        val archShape = RoundedCornerShape(
            topStart = 18.dp,
            topEnd = 18.dp,
            bottomStart = 4.dp,
            bottomEnd = 4.dp
        )
        Box(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .offset(x = 35.dp, y = (-20).dp)
                .size(width = 35.dp, height = 45.dp)
        ) {
            CottageWindowSkyCanvas(
                atmosphere = atmosphere,
                modifier = Modifier
                    .fillMaxSize()
                    .clip(archShape)
            )
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(archShape)
                    .background(
                        Brush.radialGradient(
                            colors = listOf(colors.cottageGlow.copy(alpha = 0.28f), Color.Transparent)
                        )
                    )
            )
            if (winBmp != null) {
                Image(
                    bitmap = winBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize()
                )
            }
        }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .align(Alignment.BottomStart)
                .offset(x = 6.dp, y = (-2).dp)
                .size(36.dp)
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(
                            colors.cottageGlow.copy(alpha = if (colors.isDark) 0.55f else 0.85f),
                            Color.Transparent
                        )
                    )
                )
            }
            if (lampBmp != null) {
                Image(
                    bitmap = lampBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.size(width = 22.dp, height = 34.dp)
                )
            }
        }
    }
}

@Composable
private fun CottageWindowSkyCanvas(
    atmosphere: WorldAtmosphere,
    modifier: Modifier = Modifier
) {
    val (topSky, bottomSky) = when (atmosphere.dayPhase) {
        DayPhase.DAWN -> Color(0xFFF6C6B8) to Color(0xFFFCE8C8)
        DayPhase.MORNING -> Color(0xFFB9DFF2) to Color(0xFFEAF6FB)
        DayPhase.AFTERNOON -> Color(0xFF9AD0EC) to Color(0xFFE5F2F8)
        DayPhase.EVENING -> Color(0xFF4A426E) to Color(0xFFD08C7E)
        DayPhase.NIGHT -> Color(0xFF1E2742) to Color(0xFF344368)
    }

    Canvas(modifier = modifier) {
        drawRect(brush = Brush.verticalGradient(colors = listOf(topSky, bottomSky)))
        val w = size.width
        val h = size.height

        when (atmosphere.weather) {
            RoomWeather.AURORA -> {
                val auroraPath = Path().apply {
                    moveTo(0f, h * 0.45f)
                    quadraticTo(w * 0.5f, h * 0.22f, w, h * 0.38f)
                    lineTo(w, h * 0.56f)
                    quadraticTo(w * 0.5f, h * 0.38f, 0f, h * 0.62f)
                    close()
                }
                drawPath(
                    path = auroraPath,
                    brush = Brush.horizontalGradient(
                        colors = listOf(
                            Color(0x888AE6C2),
                            Color(0x88B8A2F2),
                            Color(0x558AE6C2)
                        )
                    )
                )
            }
            RoomWeather.SNOW, RoomWeather.SPARKLES -> {
                val dotColor = if (atmosphere.weather == RoomWeather.SPARKLES) {
                    Color(0xCCFFE599)
                } else {
                    Color(0xCCFFFFFF)
                }
                val coords = listOf(
                    0.22f to 0.24f,
                    0.68f to 0.19f,
                    0.44f to 0.48f,
                    0.76f to 0.62f,
                    0.26f to 0.72f
                )
                for ((ux, uy) in coords) {
                    drawCircle(
                        color = dotColor,
                        radius = 1.4.dp.toPx(),
                        center = Offset(w * ux, h * uy)
                    )
                }
            }
            RoomWeather.SUNBEAMS, RoomWeather.CLEAR -> {
                val orbColor = if (atmosphere.dayPhase == DayPhase.NIGHT) {
                    Color(0xDDFFF4CC)
                } else {
                    Color(0xAAFFF8DC)
                }
                drawCircle(
                    color = orbColor,
                    radius = 4.dp.toPx(),
                    center = Offset(w * 0.70f, h * 0.28f)
                )
            }
        }
    }
}
