package com.peelpage.penguinjournal.core.designsystem.flight

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import kotlinx.coroutines.delay
import java.util.UUID
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

object FlightAnchorID {
    const val FISH_CHIP = "fishChip"
    const val DOCK_JOURNAL = "dockJournal"
    const val DOCK_CALENDAR = "dockCalendar"
    const val DOCK_COMPOSE = "dockCompose"
    const val DOCK_PENGUIN = "dockPenguin"
    const val DOCK_SHELF = "dockShelf"
    const val MOOD_JAR = "moodJar"
    const val PENGUIN_MOUTH = "penguinMouth"
}

data class FlightParticle(
    val id: String = UUID.randomUUID().toString(),
    val assetKey: String,
    val startPx: Offset,
    val endPx: Offset,
    val sizeDp: Dp,
    val arcLiftDp: Float,
    val spinDegrees: Float,
    val durationMs: Int,
    val delayMs: Long,
    val targetAnchor: String,
    val onArrive: (() -> Unit)? = null
)

@Stable
class PeelFlightController {
    private val anchors = mutableStateMapOf<String, Rect>()
    val particles = mutableStateListOf<FlightParticle>()
    val bouncingAnchors = mutableStateMapOf<String, Long>()

    fun registerAnchor(anchorId: String, boundsInRoot: Rect) {
        anchors[anchorId] = boundsInRoot
    }

    fun anchorCenter(anchorId: String): Offset? = anchors[anchorId]?.center

    fun launchFish(
        fromAnchor: String,
        toAnchor: String = FlightAnchorID.FISH_CHIP,
        count: Int = 3,
        onArrive: (() -> Unit)? = null
    ) {
        val start = anchorCenter(fromAnchor) ?: Offset(540f, 1200f)
        val end = anchorCenter(toAnchor) ?: return
        val clamped = count.coerceIn(1, 6)
        for (i in 0 until clamped) {
            val dx = (i - clamped / 2) * 20f
            particles += FlightParticle(
                assetKey = "stk_badge_fish_coin",
                startPx = Offset(start.x + dx, start.y),
                endPx = end,
                sizeDp = 28.dp,
                arcLiftDp = 92f + i * 14f,
                spinDegrees = if (i % 2 == 0) 24f else -24f,
                durationMs = 620,
                delayMs = i * 75L,
                targetAnchor = toAnchor,
                onArrive = if (i == clamped - 1) onArrive else null
            )
        }
    }

    fun launchSticker(
        assetKey: String,
        fromAnchor: String,
        toAnchor: String,
        sizeDp: Dp = 48.dp,
        delayMs: Long = 0L,
        onArrive: (() -> Unit)? = null
    ) {
        val start = anchorCenter(fromAnchor) ?: return
        val end = anchorCenter(toAnchor) ?: return
        particles += FlightParticle(
            assetKey = assetKey,
            startPx = start,
            endPx = end,
            sizeDp = sizeDp,
            arcLiftDp = 110f,
            spinDegrees = -16f,
            durationMs = 680,
            delayMs = delayMs,
            targetAnchor = toAnchor,
            onArrive = onArrive
        )
    }

    fun completeParticle(particle: FlightParticle) {
        particles.remove(particle)
        bouncingAnchors[particle.targetAnchor] = System.currentTimeMillis()
        particle.onArrive?.invoke()
    }
}

val LocalFlightController = staticCompositionLocalOf { PeelFlightController() }

fun Modifier.flightAnchor(anchorId: String, controller: PeelFlightController): Modifier =
    this.onGloballyPositioned { coords ->
        if (coords.isAttached) {
            controller.registerAnchor(anchorId, coords.boundsInRoot())
        }
    }

@Composable
fun PeelFlightOverlay(
    controller: PeelFlightController = LocalFlightController.current,
    modifier: Modifier = Modifier
) {
    val quietMode = LocalQuietMode.current
    if (quietMode || controller.particles.isEmpty()) return

    val context = LocalContext.current
    val density = LocalDensity.current

    Box(modifier = modifier.fillMaxSize()) {
        for (particle in controller.particles.toList()) {
            val progress = androidx.compose.runtime.remember(particle.id) { Animatable(0f) }
            LaunchedEffect(particle.id) {
                if (particle.delayMs > 0L) delay(particle.delayMs)
                progress.animateTo(
                    targetValue = 1f,
                    animationSpec = tween(
                        durationMillis = particle.durationMs,
                        easing = PeelMotion.FlightEasing
                    )
                )
                PeelHaptics.soft(context, 0.55f)
                controller.completeParticle(particle)
            }

            val t = progress.value
            val arcLiftPx = with(density) { particle.arcLiftDp.dp.toPx() }
            val halfSizePx = with(density) { (particle.sizeDp / 2).toPx() }
            val control = Offset(
                x = (particle.startPx.x + particle.endPx.x) * 0.5f,
                y = min(particle.startPx.y, particle.endPx.y) - arcLiftPx
            )
            val oneMinusT = 1f - t
            val curX = oneMinusT * oneMinusT * particle.startPx.x +
                2f * oneMinusT * t * control.x +
                t * t * particle.endPx.x
            val curY = oneMinusT * oneMinusT * particle.startPx.y +
                2f * oneMinusT * t * control.y +
                t * t * particle.endPx.y

            val scale = if (t < 0.5f) {
                0.86f + (1.20f - 0.86f) * (t / 0.5f)
            } else {
                1.20f + (0.66f - 1.20f) * ((t - 0.5f) / 0.5f)
            }
            val angle = sin(t * PI).toFloat() * particle.spinDegrees
            val alpha = if (t <= 0.86f) 1f else ((1f - t) / 0.14f).coerceIn(0f, 1f)

            StickerArtwork(
                assetKey = particle.assetKey,
                size = particle.sizeDp,
                modifier = Modifier
                    .offset {
                        IntOffset(
                            (curX - halfSizePx).roundToInt(),
                            (curY - halfSizePx).roundToInt()
                        )
                    }
                    .size(particle.sizeDp)
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                        rotationZ = angle
                        this.alpha = alpha
                    }
            )
        }
    }
}
