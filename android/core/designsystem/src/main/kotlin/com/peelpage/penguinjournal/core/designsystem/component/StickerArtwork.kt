package com.peelpage.penguinjournal.core.designsystem.component

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

enum class UIStickerAsset(val key: String) {
    NAV_JOURNAL("stk_nav_journal"),
    NAV_CALENDAR("stk_nav_calendar"),
    NAV_COMPOSE_PLUS("stk_nav_compose_plus"),
    NAV_PENGUIN_ROOM("stk_nav_penguin_room"),
    NAV_MORE_SHELF("stk_nav_more_shelf"),
    BADGE_STREAK("stk_badge_streak"),
    BADGE_FISH_COIN("stk_badge_fish_coin"),
    BADGE_PRO_CROWN("stk_badge_pro_crown"),
    BADGE_CLOUD_SYNCED("stk_badge_cloud_synced"),
    BADGE_CLOUD_LOCKED("stk_badge_cloud_locked"),
    TOOL_FONT("stk_tool_font"),
    TOOL_STICKER("stk_tool_sticker"),
    TOOL_PHOTO("stk_tool_photo"),
    TOOL_PAPER("stk_tool_paper"),
    TOOL_PROMPT("stk_tool_prompt"),
    VIEW_STICKER("stk_view_sticker"),
    VIEW_PHOTO("stk_view_photo"),
    VIEW_MOOD("stk_view_mood"),
    SHOP_STOREFRONT("stk_shop_storefront"),
    EMPTY_JOURNAL("stk_empty_journal"),
    EMPTY_SHOP("stk_empty_shop"),
    PENGUIN_IDLE("stk_penguin_idle")
}

@Composable
fun StickerArtwork(
    assetKey: String,
    size: Dp = 36.dp,
    modifier: Modifier = Modifier,
    remoteUrl: String? = null,
    strippedWhiteBorder: Boolean = false,
    contentScale: ContentScale = ContentScale.Fit,
    saturation: Float = 1f
) {
    val context = LocalContext.current
    val bitmap = remember(context, assetKey, strippedWhiteBorder) {
        if (strippedWhiteBorder) {
            AssetBitmapCache.loadStrippedDecor(context, assetKey)
        } else {
            AssetBitmapCache.load(context, assetKey)
        }
    }

    val colorFilter = remember(saturation) {
        if (saturation >= 0.99f) null
        else ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(saturation) })
    }

    if (bitmap != null) {
        Image(
            bitmap = bitmap,
            contentDescription = null,
            contentScale = contentScale,
            colorFilter = colorFilter,
            modifier = modifier.size(size)
        )
    } else if (!remoteUrl.isNullOrBlank()) {
        AsyncImage(
            model = remoteUrl,
            contentDescription = null,
            contentScale = contentScale,
            colorFilter = colorFilter,
            modifier = modifier.size(size)
        )
    } else {
        StickerPlaceholder(assetKey = assetKey, size = size, modifier = modifier)
    }
}

@Composable
fun StickerImageView(
    asset: UIStickerAsset,
    size: Dp = 36.dp,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Fit,
    saturation: Float = 1f
) {
    StickerArtwork(
        assetKey = asset.key,
        size = size,
        modifier = modifier,
        contentScale = contentScale,
        saturation = saturation
    )
}

@Composable
private fun StickerPlaceholder(
    assetKey: String,
    size: Dp,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val tint = when {
        assetKey.startsWith("stk_nav_") -> colors.lavenderSoft
        assetKey.startsWith("stk_tool_") -> colors.sageSoft
        assetKey.startsWith("stk_badge_") -> colors.butterSoft
        else -> colors.glacierSoft
    }
    val shortLabel = remember(assetKey) {
        assetKey.removePrefix("stk_").substringAfterLast("_").take(3).uppercase()
    }
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier.size(size)
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = this.size.width
            val h = this.size.height
            val outerR = w * 0.30f
            drawRoundRect(
                color = colors.stickerWhite,
                cornerRadius = CornerRadius(outerR, outerR)
            )
            val pad = 2.5.dp.toPx()
            val innerR = w * 0.26f
            drawRoundRect(
                color = tint,
                topLeft = Offset(pad, pad),
                size = Size(max(1f, w - pad * 2f), max(1f, h - pad * 2f)),
                cornerRadius = CornerRadius(innerR, innerR)
            )
            drawRoundRect(
                color = colors.inkSecondary.copy(alpha = 0.35f),
                topLeft = Offset(pad, pad),
                size = Size(max(1f, w - pad * 2f), max(1f, h - pad * 2f)),
                cornerRadius = CornerRadius(innerR, innerR),
                style = Stroke(
                    width = 1.2.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.5.dp.toPx()))
                )
            )
        }
        Text(
            text = shortLabel,
            style = PeelTypography.caption(
                sizeSp = max(9f, size.value * 0.22f),
                weight = FontWeight.SemiBold
            ),
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Clip
        )
    }
}

@Composable
fun StickerButton(
    assetKey: String,
    contentDescriptionText: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    iconSize: Dp = 32.dp,
    selected: Boolean = false,
    tiltDegrees: Float = 0f,
    dimWhenIdle: Boolean = false
) {
    val context = LocalContext.current
    val quiet = LocalQuietMode.current
    var pressed by remember { mutableStateOf(false) }

    val targetScale = when {
        pressed -> 0.92f
        selected -> 1.08f
        else -> 1.0f
    }
    val scale by animateFloatAsState(
        targetValue = targetScale,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "stickerBtnScale"
    )
    val rotation by animateFloatAsState(
        targetValue = if (selected) 0f else tiltDegrees,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "stickerBtnRot"
    )
    val alpha = if (dimWhenIdle && !selected) 0.72f else 1f
    val saturation = if (dimWhenIdle && !selected) 0.55f else 1f

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .semantics {
                role = Role.Button
                contentDescription = contentDescriptionText
            }
            .pointerInput(onClick) {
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
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                rotationZ = rotation
                this.alpha = alpha
            }
    ) {
        StickerArtwork(
            assetKey = assetKey,
            size = iconSize,
            saturation = saturation
        )
    }
}

@Composable
fun StickerGearBadgeIcon(
    side: Dp = 22.dp,
    tiltDegrees: Float = -5f,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Canvas(
        modifier = modifier
            .size(side)
            .graphicsLayer { rotationZ = tiltDegrees }
    ) {
        val w = size.width
        val cx = w * 0.5f
        val cy = size.height * 0.5f

        fun buildGearPath(scaleFactor: Float): Path {
            val outerR = w * 0.42f * scaleFactor
            val valleyR = w * 0.30f * scaleFactor
            val teeth = 6
            val path = Path()
            val step = (2.0 * PI) / (teeth * 2)
            for (i in 0 until teeth * 2) {
                val angle = i * step
                val r = if (i % 2 == 0) outerR else valleyR
                val px = cx + (cos(angle) * r).toFloat()
                val py = cy + (sin(angle) * r).toFloat()
                if (i == 0) {
                    path.moveTo(px, py)
                } else {
                    val midAngle = angle - step * 0.5
                    val ctrlR = (outerR + valleyR) * 0.52f
                    val ctrlX = cx + (cos(midAngle) * ctrlR).toFloat()
                    val ctrlY = cy + (sin(midAngle) * ctrlR).toFloat()
                    path.quadraticTo(ctrlX, ctrlY, px, py)
                }
            }
            path.close()
            return path
        }

        val dieCutPath = buildGearPath(1.12f)
        drawPath(path = dieCutPath, color = colors.stickerWhite, style = Fill)

        val gearPath = buildGearPath(0.96f)
        drawPath(
            path = gearPath,
            brush = Brush.linearGradient(
                colors = listOf(colors.sageSoft, colors.waxSage),
                start = Offset.Zero,
                end = Offset(w, w)
            ),
            style = Fill
        )
        drawPath(
            path = gearPath,
            color = colors.woodWalnut.copy(alpha = 0.88f),
            style = Stroke(width = max(1.1f, w * 0.055f))
        )

        drawCircle(
            color = colors.butterSoft,
            radius = w * 0.21f,
            center = Offset(cx, cy)
        )
        drawCircle(
            color = colors.woodWalnut.copy(alpha = 0.72f),
            radius = w * 0.21f,
            center = Offset(cx, cy),
            style = Stroke(width = max(0.9f, w * 0.04f))
        )
        drawCircle(
            color = colors.paperCream,
            radius = w * 0.11f,
            center = Offset(cx, cy)
        )
    }
}
