package com.peelpage.penguinjournal.core.designsystem.penguin

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.designsystem.theme.PenguinMochiPalette
import com.peelpage.penguinjournal.core.domain.penguin.BeakExpression
import com.peelpage.penguinjournal.core.domain.penguin.EyeExpression
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinBoneID
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinGrowthStage
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.penguin.RigPoint
import com.peelpage.penguinjournal.core.domain.penguin.RigPose
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonClipEvaluator
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonFK
import com.peelpage.penguinjournal.core.domain.penguin.SpringBoneState
import com.peelpage.penguinjournal.core.domain.penguin.WorldBoneTransform
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.util.UUID
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

data class PenguinRigPropOverride(
    val headAsset: String? = null,
    val bodyAsset: String? = null,
    val handAsset: String? = null,
    val useSpringScarf: Boolean? = null
) {
    companion object {
        val writing = PenguinRigPropOverride(handAsset = "rig_penguin_pencil_pad")
        val shopkeeper = PenguinRigPropOverride(bodyAsset = "rig_penguin_apron", useSpringScarf = false)
        val royal = PenguinRigPropOverride(headAsset = "rig_penguin_crown")
    }
}

private data class CubicSeg(
    val p0x: Float,
    val p0y: Float,
    val c1x: Float,
    val c1y: Float,
    val c2x: Float,
    val c2y: Float,
    val p3x: Float,
    val p3y: Float
)

private object MochiGeometry {
    val outerCubics = listOf(
        CubicSeg(0.000f, -0.382f, 0.146f, -0.382f, 0.234f, -0.298f, 0.238f, -0.172f),
        CubicSeg(0.238f, -0.172f, 0.242f, -0.065f, 0.268f, 0.045f, 0.264f, 0.168f),
        CubicSeg(0.264f, 0.168f, 0.258f, 0.286f, 0.162f, 0.336f, 0.000f, 0.336f),
        CubicSeg(0.000f, 0.336f, -0.162f, 0.336f, -0.258f, 0.286f, -0.264f, 0.168f),
        CubicSeg(-0.264f, 0.168f, -0.268f, 0.045f, -0.242f, -0.065f, -0.238f, -0.172f),
        CubicSeg(-0.238f, -0.172f, -0.234f, -0.298f, -0.146f, -0.382f, 0.000f, -0.382f)
    )

    val innerCreamCubics = listOf(
        CubicSeg(0.000f, -0.172f, 0.018f, -0.172f, 0.026f, -0.280f, 0.114f, -0.280f),
        CubicSeg(0.114f, -0.280f, 0.188f, -0.280f, 0.206f, -0.192f, 0.184f, -0.104f),
        CubicSeg(0.184f, -0.104f, 0.152f, -0.046f, 0.164f, 0.006f, 0.192f, 0.088f),
        CubicSeg(0.192f, 0.088f, 0.214f, 0.158f, 0.204f, 0.262f, 0.128f, 0.314f),
        CubicSeg(0.128f, 0.314f, 0.072f, 0.333f, -0.072f, 0.333f, -0.128f, 0.314f),
        CubicSeg(-0.128f, 0.314f, -0.204f, 0.262f, -0.214f, 0.158f, -0.192f, 0.088f),
        CubicSeg(-0.192f, 0.088f, -0.164f, 0.006f, -0.152f, -0.046f, -0.184f, -0.104f),
        CubicSeg(-0.184f, -0.104f, -0.206f, -0.192f, -0.188f, -0.280f, -0.114f, -0.280f),
        CubicSeg(-0.114f, -0.280f, -0.026f, -0.280f, -0.018f, -0.172f, 0.000f, -0.172f)
    )

    val crownHighlightArc = CubicSeg(-0.172f, -0.242f, -0.150f, -0.312f, -0.096f, -0.350f, -0.040f, -0.358f)

    val wingCubics = listOf(
        CubicSeg(-0.36f, -0.10f, -0.48f, 0.18f, -0.46f, 0.66f, -0.14f, 0.88f),
        CubicSeg(-0.14f, 0.88f, 0.06f, 0.98f, 0.28f, 0.88f, 0.36f, 0.64f),
        CubicSeg(0.36f, 0.64f, 0.42f, 0.40f, 0.36f, 0.08f, 0.22f, -0.12f),
        CubicSeg(0.22f, -0.12f, 0.08f, -0.26f, -0.18f, -0.26f, -0.36f, -0.10f)
    )

    val footCubics = listOf(
        CubicSeg(-0.26f, -0.22f, -0.46f, 0.02f, -0.50f, 0.34f, -0.34f, 0.44f),
        CubicSeg(-0.34f, 0.44f, -0.24f, 0.50f, -0.15f, 0.40f, -0.12f, 0.32f),
        CubicSeg(-0.12f, 0.32f, -0.08f, 0.48f, 0.08f, 0.50f, 0.13f, 0.33f),
        CubicSeg(0.13f, 0.33f, 0.18f, 0.44f, 0.30f, 0.46f, 0.38f, 0.36f),
        CubicSeg(0.38f, 0.36f, 0.48f, 0.22f, 0.40f, -0.05f, 0.22f, -0.22f),
        CubicSeg(0.22f, -0.22f, 0.06f, -0.30f, -0.10f, -0.30f, -0.26f, -0.22f)
    )

    fun subdivide2Levels(cubics: List<CubicSeg>): List<CubicSeg> {
        val out = ArrayList<CubicSeg>(cubics.size * 4)
        for (c in cubics) {
            val (a, b) = splitHalf(c)
            val (a1, a2) = splitHalf(a)
            val (b1, b2) = splitHalf(b)
            out += a1
            out += a2
            out += b1
            out += b2
        }
        return out
    }

    private fun splitHalf(c: CubicSeg): Pair<CubicSeg, CubicSeg> {
        val m01x = (c.p0x + c.c1x) * 0.5f
        val m01y = (c.p0y + c.c1y) * 0.5f
        val m12x = (c.c1x + c.c2x) * 0.5f
        val m12y = (c.c1y + c.c2y) * 0.5f
        val m23x = (c.c2x + c.p3x) * 0.5f
        val m23y = (c.c2y + c.p3y) * 0.5f
        val m012x = (m01x + m12x) * 0.5f
        val m012y = (m01y + m12y) * 0.5f
        val m123x = (m12x + m23x) * 0.5f
        val m123y = (m12y + m23y) * 0.5f
        val midX = (m012x + m123x) * 0.5f
        val midY = (m012y + m123y) * 0.5f
        return CubicSeg(c.p0x, c.p0y, m01x, m01y, m012x, m012y, midX, midY) to
            CubicSeg(midX, midY, m123x, m123y, m23x, m23y, c.p3x, c.p3y)
    }

    val subdividedOuter = subdivide2Levels(outerCubics)
    val subdividedInner = subdivide2Levels(innerCreamCubics)
    val subdividedCrown = subdivide2Levels(listOf(crownHighlightArc))

    fun smoothstep(edge0: Float, edge1: Float, x: Float): Float {
        val t = ((x - edge0) / (edge1 - edge0)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }

    fun skinPoint(
        rx: Float,
        ry: Float,
        torso: WorldBoneTransform,
        head: WorldBoneTransform,
        cx: Float,
        cy: Float,
        baseSide: Float
    ): Offset {
        val headW = 1f - smoothstep(-0.10f, 0.09f, ry)
        val tPt = applyBone(rx, ry - 0.04f, torso)
        val hPt = applyBone(rx, ry - (-0.14f), head)
        val wx = tPt.x * (1f - headW) + hPt.x * headW
        val wy = tPt.y * (1f - headW) + hPt.y * headW
        return Offset(cx + wx * baseSide, cy + wy * baseSide)
    }

    private fun applyBone(dx: Float, dy: Float, b: WorldBoneTransform): Offset {
        val sx = dx * b.scaleX.toFloat()
        val sy = dy * b.scaleY.toFloat()
        val rad = (b.rotationDeg * PI / 180.0).toFloat()
        val c = cos(rad)
        val s = sin(rad)
        val rx = sx * c - sy * s
        val ry = sx * s + sy * c
        return Offset(b.x.toFloat() + rx, b.y.toFloat() + ry)
    }

    fun coralHueMatrix(): ColorMatrix {
        val deg = -95.0 * PI / 180.0
        val cosVal = cos(deg).toFloat()
        val sinVal = sin(deg).toFloat()
        val lumR = 0.213f
        val lumG = 0.715f
        val lumB = 0.072f
        return ColorMatrix(
            floatArrayOf(
                lumR + cosVal * (1 - lumR) + sinVal * (-lumR),
                lumG + cosVal * (-lumG) + sinVal * (-lumG),
                lumB + cosVal * (-lumB) + sinVal * (1 - lumB),
                0f, 0f,
                lumR + cosVal * (-lumR) + sinVal * 0.143f,
                lumG + cosVal * (1 - lumG) + sinVal * 0.140f,
                lumB + cosVal * (-lumB) + sinVal * (-0.283f),
                0f, 0f,
                lumR + cosVal * (-lumR) + sinVal * (-(1 - lumR)),
                lumG + cosVal * (-lumG) + sinVal * lumG,
                lumB + cosVal * (1 - lumB) + sinVal * lumB,
                0f, 0f,
                0f, 0f, 0f, 1f, 0f
            )
        )
    }
}

private fun resolveItemToAssetKey(itemId: String?): String? {
    if (itemId.isNullOrBlank()) return null
    return when (itemId) {
        "gacha_knit_hat" -> "stk_outfit_head_knit"
        "gacha_crown_penguin" -> "stk_item_gacha_crown"
        "gacha_sailor_collar" -> "stk_outfit_neck_sailor"
        "gacha_aurora_wings" -> "stk_outfit_aura_aurora"
        "legacy_scarf" -> "stk_outfit_neck_scarf"
        "legacy_bow" -> "stk_outfit_head_bow"
        "legacy_star" -> "stk_outfit_aura_star"
        else -> if (itemId.startsWith("stk_") || itemId.startsWith("rig_")) itemId else "stk_$itemId"
    }
}

@Composable
fun PenguinRigView(
    pose: RigPose,
    state: PenguinAnimState = PenguinAnimState.IDLE,
    outfitSlots: Map<String, String> = emptyMap(),
    stage: PenguinGrowthStage = PenguinGrowthStage.EXPLORER,
    size: Dp = 148.dp,
    turnScaleX: Float = 1f,
    showGroundShadow: Boolean = true,
    propOverride: PenguinRigPropOverride? = null,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val shadowColor = Palette.current.shadow

    val neckRawId = outfitSlots["neck"].orEmpty()
    val useSpringScarf = propOverride?.useSpringScarf
        ?: (neckRawId.contains("scarf", ignoreCase = true) || neckRawId == "outfit_neck_sage")
    val isCoralScarf = neckRawId == "outfit_neck_scarf" || neckRawId == "legacy_scarf"

    val auraAsset = resolveItemToAssetKey(outfitSlots["aura"])
    val headAsset = propOverride?.headAsset
        ?: resolveItemToAssetKey(outfitSlots["head"])
        ?: if (state == PenguinAnimState.ROYAL_POSE) "rig_penguin_crown" else null
    val bodyAsset = propOverride?.bodyAsset
        ?: resolveItemToAssetKey(outfitSlots["body"])
        ?: if (state == PenguinAnimState.SHOPKEEPER) "rig_penguin_apron" else null
    val handAsset = propOverride?.handAsset
        ?: if (state == PenguinAnimState.WRITING) "rig_penguin_pencil_pad" else resolveItemToAssetKey(outfitSlots["hand"])
    val staticNeckAsset = if (!useSpringScarf) resolveItemToAssetKey(neckRawId) else null

    val grainBmp = remember(context) { AssetBitmapCache.load(context, "rig_penguin_torso") }
    val scarfNeckBmp = remember(context, useSpringScarf) {
        if (useSpringScarf) AssetBitmapCache.load(context, "rig_penguin_scarf_neck") else null
    }
    val scarfTailBmp = remember(context, useSpringScarf) {
        if (useSpringScarf) AssetBitmapCache.load(context, "rig_penguin_scarf_tail") else null
    }
    val staticNeckBmp = remember(context, staticNeckAsset) {
        staticNeckAsset?.let { AssetBitmapCache.load(context, it) }
    }
    val auraBmp = remember(context, auraAsset) { auraAsset?.let { AssetBitmapCache.load(context, it) } }
    val bodyBmp = remember(context, bodyAsset) { bodyAsset?.let { AssetBitmapCache.load(context, it) } }
    val headBmp = remember(context, headAsset) { headAsset?.let { AssetBitmapCache.load(context, it) } }
    val handBmp = remember(context, handAsset) {
        if (handAsset == "rig_penguin_pencil_pad") {
            AssetBitmapCache.load(context, "rig_penguin_pencil")
        } else {
            handAsset?.let { AssetBitmapCache.load(context, it) }
        }
    }
    val padBmp = remember(context, handAsset) {
        if (handAsset == "rig_penguin_pencil_pad") AssetBitmapCache.load(context, "rig_penguin_pencil_pad") else null
    }

    val coralFilter = remember(isCoralScarf) {
        if (isCoralScarf) ColorFilter.colorMatrix(MochiGeometry.coralHueMatrix()) else null
    }

    val world = remember(pose) { SkeletonFK.evaluateWorldTransforms(pose) }

    Canvas(modifier = modifier.size(size)) {
        val canvasW = this.size.width
        val canvasH = this.size.height
        if (canvasW <= 0f || canvasH <= 0f) return@Canvas
        val cx = canvasW * 0.5f
        val cy = canvasH * 0.5f
        val baseSide = canvasW * stage.scaleMultiplier.toFloat()

        // Z0: Ground contact shadow
        if (showGroundShadow) {
            val shW = 0.54f * pose.clampedShadowScale.toFloat() * baseSide
            val shH = 0.12f * baseSide
            drawOval(
                color = shadowColor.copy(alpha = 0.16f),
                topLeft = Offset(cx - shW * 0.5f, cy + 0.425f * baseSide - shH * 0.5f),
                size = Size(shW, shH)
            )
        }

        // Z1: Back aura
        if (auraBmp != null) {
            val auraWorld = world.getValue(PenguinBoneID.AURA_SOCKET)
            drawSocketSprite(
                bitmap = auraBmp,
                bone = auraWorld,
                cx = cx,
                cy = cy,
                baseSide = baseSide,
                wRatio = 1.06f,
                hRatio = 1.06f,
                pivotX = 0.5f,
                pivotY = 0.5f,
                alpha = 0.92f
            )
        }

        withTransform({
            scale(scaleX = turnScaleX, scaleY = 1f, pivot = Offset(cx, cy))
        }) {
            val torsoW = world.getValue(PenguinBoneID.TORSO)
            val headW = world.getValue(PenguinBoneID.HEAD)
            val lFootW = world.getValue(PenguinBoneID.LEFT_FOOT)
            val rFootW = world.getValue(PenguinBoneID.RIGHT_FOOT)
            val lFlipW = world.getValue(PenguinBoneID.LEFT_FLIPPER)
            val rFlipW = world.getValue(PenguinBoneID.RIGHT_FLIPPER)

            val leftInward = -(lFlipW.rotationDeg - torsoW.rotationDeg).toFloat()
            val rightInward = (rFlipW.rotationDeg - torsoW.rotationDeg).toFloat()
            val leftHugAlpha = MochiGeometry.smoothstep(6f, 16f, leftInward)
            val rightHugAlpha = MochiGeometry.smoothstep(6f, 16f, rightInward)

            val outerStroke = max(1.4f, baseSide * 0.0155f)
            val innerStroke = max(1.0f, baseSide * 0.0090f)

            // Z2a: Feet
            drawFoot(lFootW, cx, cy, baseSide, outerStroke, mirrorX = false)
            drawFoot(rFootW, cx, cy, baseSide, outerStroke, mirrorX = true)

            // Z2b: Outstretched wings
            if (leftHugAlpha < 0.99f) {
                drawWing(
                    flipper = lFlipW,
                    torso = torsoW,
                    head = headW,
                    shoulderRestX = -0.204f,
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    outerStroke = outerStroke,
                    mirrorX = false,
                    lengthMult = 1f,
                    alpha = 1f - leftHugAlpha
                )
            }
            if (rightHugAlpha < 0.99f) {
                drawWing(
                    flipper = rFlipW,
                    torso = torsoW,
                    head = headW,
                    shoulderRestX = 0.204f,
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    outerStroke = outerStroke,
                    mirrorX = true,
                    lengthMult = 1f,
                    alpha = 1f - rightHugAlpha
                )
            }

            // Z2c: Unified Mochi Body + Cream Belly + Blush + Eyes + Beak
            val bodyOuterPath = buildSkinnedCubicPath(MochiGeometry.subdividedOuter, torsoW, headW, cx, cy, baseSide, close = true)
            drawPath(
                path = bodyOuterPath,
                color = PenguinMochiPalette.outlineInk,
                style = Stroke(width = outerStroke * 2f, join = StrokeJoin.Round, cap = StrokeCap.Round)
            )
            drawPath(
                path = bodyOuterPath,
                brush = Brush.verticalGradient(
                    0.0f to PenguinMochiPalette.coatTop,
                    0.58f to PenguinMochiPalette.coatMid,
                    1.0f to PenguinMochiPalette.coatHip,
                    startY = cy - 0.38f * baseSide,
                    endY = cy + 0.34f * baseSide
                ),
                style = Fill
            )
            if (grainBmp != null) {
                clipPath(bodyOuterPath) {
                    val gSide = (1.12f * baseSide).roundToInt()
                    drawImage(
                        image = grainBmp,
                        dstOffset = IntOffset((cx - gSide * 0.5f).roundToInt(), (cy - gSide * 0.5f).roundToInt()),
                        dstSize = IntSize(gSide, gSide),
                        alpha = 0.42f,
                        blendMode = BlendMode.Multiply
                    )
                }
            }

            val crownPath = buildSkinnedCubicPath(MochiGeometry.subdividedCrown, torsoW, headW, cx, cy, baseSide, close = false)
            drawPath(
                path = crownPath,
                color = PenguinMochiPalette.crownHighlight,
                style = Stroke(width = max(2.0f, baseSide * 0.023f), cap = StrokeCap.Round)
            )

            val creamPath = buildSkinnedCubicPath(MochiGeometry.subdividedInner, torsoW, headW, cx, cy, baseSide, close = true)
            drawPath(path = creamPath, color = PenguinMochiPalette.bellyCream, style = Fill)
            clipPath(creamPath) {
                val bellyCenter = MochiGeometry.skinPoint(0f, 0.315f, torsoW, headW, cx, cy, baseSide)
                val bw = 0.40f * baseSide
                val bh = 0.12f * baseSide
                drawOval(
                    color = PenguinMochiPalette.bellyWarmShade,
                    topLeft = Offset(bellyCenter.x - bw * 0.5f, bellyCenter.y - bh * 0.5f),
                    size = Size(bw, bh)
                )
            }
            drawPath(
                path = creamPath,
                color = PenguinMochiPalette.innerDividerInk,
                style = Stroke(width = innerStroke, join = StrokeJoin.Round)
            )

            drawFaceFeatures(pose, world, cx, cy, baseSide)

            // Z3: Body outfit / apron (fitted garments clipped strictly inside bodyOuterPath to meet wing roots seamlessly)
            if (bodyBmp != null) {
                val isApron = bodyAsset == "rig_penguin_apron"
                val isOveralls = bodyAsset == "stk_outfit_body_overalls"
                val bodyBone = world.getValue(PenguinBoneID.BODY_SOCKET)
                if (isApron) {
                    drawSocketSprite(
                        bitmap = bodyBmp,
                        bone = bodyBone,
                        cx = cx,
                        cy = cy,
                        baseSide = baseSide,
                        wRatio = 0.58f,
                        hRatio = 0.46f,
                        pivotX = 0.5f,
                        pivotY = 0.30f
                    )
                } else {
                    clipPath(bodyOuterPath) {
                        drawSocketSprite(
                            bitmap = bodyBmp,
                            bone = bodyBone,
                            cx = cx,
                            cy = cy,
                            baseSide = baseSide,
                            wRatio = if (isOveralls) 0.66f else 0.61f,
                            hRatio = if (isOveralls) 0.54f else 0.61f,
                            pivotX = 0.5f,
                            pivotY = if (isOveralls) 0.48f else 0.50f
                        )
                    }
                }
            }

            // Z4a & Z4b: Spring scarf or static neck accessory
            if (useSpringScarf && scarfTailBmp != null && scarfNeckBmp != null) {
                drawSocketSprite(
                    bitmap = scarfTailBmp,
                    bone = world.getValue(PenguinBoneID.SCARF_TAIL_1),
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = 0.30f,
                    hRatio = 0.30f,
                    pivotX = 0.5f,
                    pivotY = 0.12f,
                    clipVerticalRange = 0.0f..0.58f,
                    colorFilter = coralFilter
                )
                drawSocketSprite(
                    bitmap = scarfTailBmp,
                    bone = world.getValue(PenguinBoneID.SCARF_TAIL_2),
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = 0.30f,
                    hRatio = 0.30f,
                    pivotX = 0.5f,
                    pivotY = 0.413f,
                    clipVerticalRange = 0.40f..1.0f,
                    colorFilter = coralFilter
                )
                drawSocketSprite(
                    bitmap = scarfNeckBmp,
                    bone = world.getValue(PenguinBoneID.SCARF_NECK),
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = 0.55f,
                    hRatio = 0.24f,
                    pivotX = 0.5f,
                    pivotY = 0.5f,
                    colorFilter = coralFilter
                )
            } else if (staticNeckBmp != null) {
                val neckBone = world.getValue(PenguinBoneID.NECK_SOCKET)
                drawSocketSprite(
                    bitmap = staticNeckBmp,
                    bone = neckBone.copy(y = neckBone.y + 0.052),
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = 0.42f,
                    hRatio = 0.28f,
                    pivotX = 0.5f,
                    pivotY = 0.5f
                )
            }

            // Z5: Writing sketchpad
            if (padBmp != null) {
                drawSocketSprite(
                    bitmap = padBmp,
                    bone = torsoW.copy(
                        x = torsoW.x - 0.052,
                        y = torsoW.y + 0.135,
                        rotationDeg = torsoW.rotationDeg - 6.0
                    ),
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = 0.29f,
                    hRatio = 0.29f,
                    pivotX = 0.5f,
                    pivotY = 0.5f
                )
            }

            // Z6: Front hug flippers clipped inside body
            if (leftHugAlpha > 0.01f || rightHugAlpha > 0.01f) {
                clipPath(bodyOuterPath) {
                    if (leftHugAlpha > 0.01f) {
                        drawWing(
                            flipper = lFlipW,
                            torso = torsoW,
                            head = headW,
                            shoulderRestX = -0.204f,
                            cx = cx,
                            cy = cy,
                            baseSide = baseSide,
                            outerStroke = outerStroke,
                            mirrorX = false,
                            lengthMult = 1.08f,
                            alpha = leftHugAlpha
                        )
                    }
                    if (rightHugAlpha > 0.01f) {
                        drawWing(
                            flipper = rFlipW,
                            torso = torsoW,
                            head = headW,
                            shoulderRestX = 0.204f,
                            cx = cx,
                            cy = cy,
                            baseSide = baseSide,
                            outerStroke = outerStroke,
                            mirrorX = true,
                            lengthMult = 1.08f,
                            alpha = rightHugAlpha
                        )
                    }
                }
            }

            // Z7: Hand prop / pencil
            if (handBmp != null) {
                val handSocket = world.getValue(PenguinBoneID.HAND_SOCKET)
                val isPencil = handAsset == "rig_penguin_pencil_pad"
                val isUprightProp = handAsset == "stk_outfit_hand_teacup" || handAsset == "stk_outfit_hand_lantern"
                val adjustedHand = when {
                    isPencil -> handSocket.copy(
                        x = handSocket.x - 0.018,
                        y = handSocket.y + 0.105,
                        rotationDeg = handSocket.rotationDeg - 28.0
                    )
                    isUprightProp -> handSocket.copy(
                        rotationDeg = (handSocket.rotationDeg * 0.10).coerceIn(-8.0, 8.0)
                    )
                    else -> handSocket
                }
                drawSocketSprite(
                    bitmap = handBmp,
                    bone = adjustedHand,
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = if (isPencil) 0.21f else 0.30f,
                    hRatio = if (isPencil) 0.21f else 0.30f,
                    pivotX = if (isPencil) 0.48f else 0.5f,
                    pivotY = if (isPencil) 0.52f else 0.5f
                )
            }

            // Z8: Headwear / crown
            if (headBmp != null) {
                val isCrown = headAsset == "rig_penguin_crown"
                drawSocketSprite(
                    bitmap = headBmp,
                    bone = world.getValue(PenguinBoneID.HEAD_SOCKET),
                    cx = cx,
                    cy = cy,
                    baseSide = baseSide,
                    wRatio = if (isCrown) 0.29f else 0.42f,
                    hRatio = if (isCrown) 0.24f else 0.36f,
                    pivotX = 0.5f,
                    pivotY = if (isCrown) 0.84f else 0.72f
                )
            }
        }
    }
}

private fun buildSkinnedCubicPath(
    segments: List<CubicSeg>,
    torso: WorldBoneTransform,
    head: WorldBoneTransform,
    cx: Float,
    cy: Float,
    baseSide: Float,
    close: Boolean
): Path {
    val path = Path()
    if (segments.isEmpty()) return path
    val first = MochiGeometry.skinPoint(segments[0].p0x, segments[0].p0y, torso, head, cx, cy, baseSide)
    path.moveTo(first.x, first.y)
    for (seg in segments) {
        val c1 = MochiGeometry.skinPoint(seg.c1x, seg.c1y, torso, head, cx, cy, baseSide)
        val c2 = MochiGeometry.skinPoint(seg.c2x, seg.c2y, torso, head, cx, cy, baseSide)
        val p3 = MochiGeometry.skinPoint(seg.p3x, seg.p3y, torso, head, cx, cy, baseSide)
        path.cubicTo(c1.x, c1.y, c2.x, c2.y, p3.x, p3.y)
    }
    if (close) path.close()
    return path
}

private fun DrawScope.drawFoot(
    foot: WorldBoneTransform,
    cx: Float,
    cy: Float,
    baseSide: Float,
    outerStroke: Float,
    mirrorX: Boolean
) {
    val fw = 0.168f * baseSide * foot.scaleX.toFloat() * (if (mirrorX) -1f else 1f)
    val fh = 0.144f * baseSide * foot.scaleY.toFloat()
    val fx = cx + foot.x.toFloat() * baseSide
    val fy = cy + foot.y.toFloat() * baseSide

    withTransform({
        translate(fx, fy)
        rotate(foot.rotationDeg.toFloat(), pivot = Offset.Zero)
    }) {
        val p = Path()
        val segs = MochiGeometry.footCubics
        p.moveTo(segs[0].p0x * fw, segs[0].p0y * fh)
        for (s in segs) {
            p.cubicTo(s.c1x * fw, s.c1y * fh, s.c2x * fw, s.c2y * fh, s.p3x * fw, s.p3y * fh)
        }
        p.close()
        drawPath(
            path = p,
            color = PenguinMochiPalette.outlineInk,
            style = Stroke(width = outerStroke * 1.8f, join = StrokeJoin.Round)
        )
        drawPath(
            path = p,
            brush = Brush.verticalGradient(
                colors = listOf(PenguinMochiPalette.footGoldTop, PenguinMochiPalette.footGoldBottom),
                startY = -0.3f * fh,
                endY = 0.5f * fh
            ),
            style = Fill
        )
    }
}

private fun DrawScope.drawWing(
    flipper: WorldBoneTransform,
    torso: WorldBoneTransform,
    head: WorldBoneTransform,
    shoulderRestX: Float,
    cx: Float,
    cy: Float,
    baseSide: Float,
    outerStroke: Float,
    mirrorX: Boolean,
    lengthMult: Float,
    alpha: Float
) {
    val anchor = MochiGeometry.skinPoint(shoulderRestX, -0.036f, torso, head, cx, cy, baseSide)
    val flW = 0.192f * baseSide * flipper.scaleX.toFloat() * (if (mirrorX) -1f else 1f)
    val flH = 0.228f * lengthMult * baseSide * flipper.scaleY.toFloat()

    withTransform({
        translate(anchor.x, anchor.y)
        rotate(flipper.rotationDeg.toFloat(), pivot = Offset.Zero)
    }) {
        val p = Path()
        val segs = MochiGeometry.wingCubics
        p.moveTo(segs[0].p0x * flW, segs[0].p0y * flH)
        for (s in segs) {
            p.cubicTo(s.c1x * flW, s.c1y * flH, s.c2x * flW, s.c2y * flH, s.p3x * flW, s.p3y * flH)
        }
        p.close()
        drawPath(
            path = p,
            color = PenguinMochiPalette.outlineInk.copy(alpha = alpha),
            style = Stroke(width = outerStroke * 1.9f, join = StrokeJoin.Round)
        )
        drawPath(
            path = p,
            color = PenguinMochiPalette.coatMid.copy(alpha = alpha),
            style = Fill
        )
    }
}

private fun DrawScope.drawFaceFeatures(
    pose: RigPose,
    world: Map<PenguinBoneID, WorldBoneTransform>,
    cx: Float,
    cy: Float,
    baseSide: Float
) {
    val blushBone = world.getValue(PenguinBoneID.BLUSH)
    val eyesBone = world.getValue(PenguinBoneID.EYES)
    val beakBone = world.getValue(PenguinBoneID.BEAK)

    // Blush
    val blushAlpha = (0.34f * pose.clampedBlushIntensity.toFloat()).coerceIn(0f, 0.72f)
    val blushHalfSpan = 0.132f * baseSide
    val blushW = 0.072f * baseSide * blushBone.scaleX.toFloat()
    val blushH = 0.044f * baseSide * blushBone.scaleY.toFloat()
    val blushCenterX = cx + blushBone.x.toFloat() * baseSide
    val blushCenterY = cy + blushBone.y.toFloat() * baseSide
    withTransform({
        rotate(blushBone.rotationDeg.toFloat(), pivot = Offset(blushCenterX, blushCenterY))
    }) {
        drawOval(
            color = PenguinMochiPalette.blushRose.copy(alpha = blushAlpha),
            topLeft = Offset(blushCenterX - blushHalfSpan - blushW * 0.5f, blushCenterY - blushH * 0.5f),
            size = Size(blushW, blushH)
        )
        drawOval(
            color = PenguinMochiPalette.blushRose.copy(alpha = blushAlpha),
            topLeft = Offset(blushCenterX + blushHalfSpan - blushW * 0.5f, blushCenterY - blushH * 0.5f),
            size = Size(blushW, blushH)
        )
    }

    // Eyes
    val gazeDx = pose.gazeOffset.x.toFloat() * 0.015f * baseSide
    val gazeDy = pose.gazeOffset.y.toFloat() * 0.012f * baseSide
    val eyeCenterX = cx + eyesBone.x.toFloat() * baseSide + gazeDx
    val eyeCenterY = cy + eyesBone.y.toFloat() * baseSide + gazeDy
    val eyeHalfSpan = 0.098f * baseSide
    val eyeStroke = max(1.5f, 0.0165f * baseSide)
    val openSquash = max(0.12f, 1f - pose.clampedBlinkAmount.toFloat() * 0.88f)

    withTransform({
        rotate(eyesBone.rotationDeg.toFloat(), pivot = Offset(eyeCenterX, eyeCenterY))
    }) {
        for (side in listOf(-1f, 1f)) {
            val ex = eyeCenterX + side * eyeHalfSpan
            val ey = eyeCenterY
            when (pose.eyes) {
                EyeExpression.OPEN, EyeExpression.FOCUSED, EyeExpression.PLEADING -> {
                    val isPlead = pose.eyes == EyeExpression.PLEADING
                    val isFocus = pose.eyes == EyeExpression.FOCUSED
                    val ew = (if (isPlead) 0.062f else if (isFocus) 0.043f else 0.046f) * baseSide
                    val eh = (if (isPlead) 0.070f else if (isFocus) 0.056f else 0.062f) * baseSide * openSquash
                    drawOval(
                        color = PenguinMochiPalette.eyeEspresso,
                        topLeft = Offset(ex - ew * 0.5f, ey - eh * 0.5f),
                        size = Size(ew, eh)
                    )
                    if (openSquash > 0.38f) {
                        val cr = ew * (if (isPlead) 0.17f else 0.15f)
                        drawCircle(
                            color = PenguinMochiPalette.catchlightCream,
                            radius = cr,
                            center = Offset(ex - ew * 0.16f, ey - eh * 0.20f)
                        )
                        if (isPlead) {
                            drawCircle(
                                color = PenguinMochiPalette.catchlightCream.copy(alpha = 0.88f),
                                radius = cr * 0.55f,
                                center = Offset(ex + ew * 0.16f, ey + eh * 0.18f)
                            )
                        }
                    }
                }
                EyeExpression.HAPPY, EyeExpression.BLISS -> {
                    val hw = (if (pose.eyes == EyeExpression.BLISS) 0.035f else 0.032f) * baseSide
                    val hh = (if (pose.eyes == EyeExpression.BLISS) 0.031f else 0.027f) * baseSide
                    val arc = Path().apply {
                        moveTo(ex - hw, ey + hh * 0.25f)
                        cubicTo(
                            ex - hw * 0.45f, ey - hh,
                            ex + hw * 0.45f, ey - hh,
                            ex + hw, ey + hh * 0.25f
                        )
                    }
                    drawPath(
                        path = arc,
                        color = PenguinMochiPalette.outlineInk,
                        style = Stroke(width = eyeStroke, cap = StrokeCap.Round)
                    )
                }
                EyeExpression.BLINK, EyeExpression.SLEEPY -> {
                    val hw = 0.030f * baseSide
                    val hh = 0.014f * baseSide
                    val arc = Path().apply {
                        moveTo(ex - hw, ey - hh * 0.2f)
                        quadraticTo(ex, ey + hh, ex + hw, ey - hh * 0.2f)
                    }
                    drawPath(
                        path = arc,
                        color = PenguinMochiPalette.outlineInk,
                        style = Stroke(width = eyeStroke, cap = StrokeCap.Round)
                    )
                }
            }
        }
    }

    // Beak
    val bx = cx + beakBone.x.toFloat() * baseSide + gazeDx * 0.45f
    val by = cy + beakBone.y.toFloat() * baseSide + gazeDy * 0.45f
    val kw = 0.055f * baseSide * beakBone.scaleX.toFloat()
    val kh = 0.052f * baseSide * beakBone.scaleY.toFloat()

    withTransform({
        rotate(beakBone.rotationDeg.toFloat(), pivot = Offset(bx, by))
    }) {
        when (pose.beak) {
            BeakExpression.CLOSED -> {
                val p = buildDiamondBeakPath(bx, by, kw, kh * 0.86f)
                drawPath(path = p, color = PenguinMochiPalette.beakGold, style = Fill)
                drawPath(
                    path = p,
                    color = PenguinMochiPalette.beakInk,
                    style = Stroke(width = max(1.1f, baseSide * 0.010f), join = StrokeJoin.Round)
                )
                drawOval(
                    color = PenguinMochiPalette.beakHighlight,
                    topLeft = Offset(bx - kw * 0.38f, by - kh * 0.30f),
                    size = Size(kw * 0.76f, kh * 0.26f)
                )
            }
            BeakExpression.SMILE_OPEN, BeakExpression.CHOMP -> {
                val openMult = if (pose.beak == BeakExpression.CHOMP) 1.16f else 1.02f
                val p = buildDiamondBeakPath(bx, by, kw, kh * openMult)
                drawPath(path = p, color = PenguinMochiPalette.beakGold, style = Fill)
                val mouth = buildDiamondBeakPath(bx, by + kh * 0.14f, kw * 0.62f, kh * 0.56f * openMult)
                drawPath(path = mouth, color = PenguinMochiPalette.mouthCoral, style = Fill)
                drawOval(
                    color = PenguinMochiPalette.tonguePink,
                    topLeft = Offset(bx - kw * 0.28f, by + kh * 0.12f),
                    size = Size(kw * 0.56f, kh * 0.28f)
                )
                drawPath(
                    path = p,
                    color = PenguinMochiPalette.beakInk,
                    style = Stroke(width = max(1.1f, baseSide * 0.010f), join = StrokeJoin.Round)
                )
            }
            BeakExpression.O_MOUTH -> {
                drawOval(
                    color = PenguinMochiPalette.beakGold,
                    topLeft = Offset(bx - kw * 0.54f, by - kh * 0.52f),
                    size = Size(kw * 1.08f, kh * 1.04f)
                )
                drawOval(
                    color = PenguinMochiPalette.mouthCoral,
                    topLeft = Offset(bx - kw * 0.30f, by - kh * 0.26f),
                    size = Size(kw * 0.60f, kh * 0.58f)
                )
                drawOval(
                    color = PenguinMochiPalette.beakInk,
                    topLeft = Offset(bx - kw * 0.54f, by - kh * 0.52f),
                    size = Size(kw * 1.08f, kh * 1.04f),
                    style = Stroke(width = max(1.1f, baseSide * 0.010f))
                )
            }
        }
    }
}

private fun buildDiamondBeakPath(bx: Float, by: Float, kw: Float, kh: Float): Path = Path().apply {
    moveTo(bx, by - kh * 0.52f)
    quadraticTo(bx + kw * 1.05f, by - kh * 0.08f, bx + kw * 0.78f, by + kh * 0.12f)
    quadraticTo(bx, by + kh * 0.62f, bx - kw * 0.78f, by + kh * 0.12f)
    quadraticTo(bx - kw * 1.05f, by - kh * 0.08f, bx, by - kh * 0.52f)
    close()
}

private fun DrawScope.drawSocketSprite(
    bitmap: ImageBitmap,
    bone: WorldBoneTransform,
    cx: Float,
    cy: Float,
    baseSide: Float,
    wRatio: Float,
    hRatio: Float,
    pivotX: Float,
    pivotY: Float,
    alpha: Float = 1f,
    clipVerticalRange: ClosedFloatingPointRange<Float>? = null,
    colorFilter: ColorFilter? = null
) {
    val w = wRatio * baseSide
    val h = hRatio * baseSide
    val px = cx + bone.x.toFloat() * baseSide
    val py = cy + bone.y.toFloat() * baseSide
    val topLeftX = px - pivotX * w
    val topLeftY = py - pivotY * h

    withTransform({
        rotate(bone.rotationDeg.toFloat(), pivot = Offset(px, py))
        scale(bone.scaleX.toFloat(), bone.scaleY.toFloat(), pivot = Offset(px, py))
    }) {
        if (clipVerticalRange != null) {
            val cTop = topLeftY + h * clipVerticalRange.start
            val cBottom = topLeftY + h * clipVerticalRange.endInclusive
            clipRect(left = topLeftX - w, top = cTop, right = topLeftX + w * 2f, bottom = cBottom) {
                drawImage(
                    image = bitmap,
                    dstOffset = IntOffset(topLeftX.roundToInt(), topLeftY.roundToInt()),
                    dstSize = IntSize(w.roundToInt(), h.roundToInt()),
                    alpha = alpha,
                    colorFilter = colorFilter
                )
            }
        } else {
            drawImage(
                image = bitmap,
                dstOffset = IntOffset(topLeftX.roundToInt(), topLeftY.roundToInt()),
                dstSize = IntSize(w.roundToInt(), h.roundToInt()),
                alpha = alpha,
                colorFilter = colorFilter
            )
        }
    }
}

private data class FloatingPenguinParticle(
    val id: String = UUID.randomUUID().toString(),
    val assetKey: String,
    val startOffsetX: Float
)

@Composable
fun InteractivePenguinView(
    penguinState: PenguinState? = null,
    baseState: PenguinAnimState? = null,
    fullnessTierOverride: PenguinFullnessTier? = null,
    outfitSlotsOverride: Map<String, String>? = null,
    stageOverride: PenguinGrowthStage? = null,
    size: Dp = 148.dp,
    animated: Boolean = true,
    allowDrag: Boolean = false,
    allowWander: Boolean = false,
    wanderRange: Dp = 52.dp,
    speechBubble: String? = null,
    showGroundShadow: Boolean = true,
    propOverride: PenguinRigPropOverride? = null,
    onTap: (() -> Unit)? = null,
    onPetTick: (() -> Unit)? = null,
    onDrop: (() -> Unit)? = null,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val quiet = LocalQuietMode.current
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val allowsMotion = animated && PeelMotion.allowsAmbientMotion(reduceMotion, quiet)
    val scope = rememberCoroutineScope()

    val resolvedStage = stageOverride
        ?: penguinState?.let { PenguinLeveling.progress(it.clampedAffectionXP).stage }
        ?: PenguinGrowthStage.EXPLORER
    val resolvedTier = fullnessTierOverride
        ?: penguinState?.let { PenguinCare.effectiveFullnessTier(it) }
        ?: PenguinFullnessTier.COZY
    val resolvedOutfits = outfitSlotsOverride ?: penguinState?.outfit.orEmpty()
    val resolvedBaseState = baseState
        ?: penguinState?.let { PenguinAnimState.fromMood(PenguinCare.effectiveMood(it)) }
        ?: PenguinAnimState.IDLE

    var interactionState by remember { mutableStateOf<PenguinAnimState?>(null) }
    var wanderState by remember { mutableStateOf<PenguinAnimState?>(null) }
    var wanderOffsetXDp by remember { mutableFloatStateOf(0f) }
    var turnHopYDp by remember { mutableFloatStateOf(0f) }
    var facingLeft by remember { mutableStateOf(false) }

    var dragOffsetPx by remember { mutableStateOf(Offset.Zero) }
    var gazeTarget by remember { mutableStateOf(RigPoint.zero) }
    var horizAccel by remember { mutableDoubleStateOf(0.0) }
    var vertAccel by remember { mutableDoubleStateOf(0.0) }

    val springState = remember { SpringBoneState() }
    var animTimeSec by remember { mutableDoubleStateOf(0.0) }
    var prevState by remember { mutableStateOf(resolvedBaseState) }
    var activeState by remember { mutableStateOf(resolvedBaseState) }
    var stateSwitchTimeSec by remember { mutableDoubleStateOf(-1.0) }

    val particles = remember { mutableStateListOf<FloatingPenguinParticle>() }

    val targetAnimState = interactionState ?: wanderState ?: resolvedBaseState
    LaunchedEffect(targetAnimState) {
        if (targetAnimState != activeState) {
            prevState = activeState
            activeState = targetAnimState
            stateSwitchTimeSec = animTimeSec
        }
    }

    // 60/120Hz animation & spring physics loop
    LaunchedEffect(allowsMotion) {
        if (!allowsMotion) return@LaunchedEffect
        var lastNanos = 0L
        while (isActive) {
            withFrameNanos { nanos ->
                if (lastNanos != 0L) {
                    val dt = ((nanos - lastNanos) / 1_000_000_000.0).coerceIn(0.0, 0.05)
                    animTimeSec += dt
                    springState.step(
                        dt = dt,
                        horizontalAccel = horizAccel,
                        verticalAccel = vertAccel,
                        targetGaze = gazeTarget
                    )
                    horizAccel *= 0.82
                    vertAccel *= 0.82
                }
                lastNanos = nanos
            }
        }
    }

    // Autonomous cottage stroll
    LaunchedEffect(allowWander, allowsMotion, resolvedBaseState, resolvedTier) {
        if (!allowWander || !allowsMotion || resolvedBaseState != PenguinAnimState.IDLE ||
            resolvedTier == PenguinFullnessTier.HUNGRY
        ) {
            wanderState = null
            wanderOffsetXDp = 0f
            return@LaunchedEffect
        }
        val rng = Random(0x50495057)
        val rangeScale = when (resolvedTier) {
            PenguinFullnessTier.PECKISH -> 0.55f
            PenguinFullnessTier.ENERGIZED -> 1.18f
            else -> 1.0f
        }
        val maxRange = wanderRange.value * rangeScale
        while (isActive) {
            delay(rng.nextLong(3200L, 5600L))
            if (interactionState != null) continue
            if (rng.nextFloat() < 0.25f) {
                wanderState = PenguinAnimState.WAVING
                delay(1350L)
                wanderState = null
                continue
            }
            val targetX = rng.nextFloat() * (maxRange * 2f) - maxRange
            val dist = kotlin.math.abs(targetX - wanderOffsetXDp)
            if (dist < 18f) continue
            val willFaceLeft = targetX < wanderOffsetXDp
            if (willFaceLeft != facingLeft) {
                facingLeft = willFaceLeft
                turnHopYDp = -7f
                delay(140L)
                turnHopYDp = 0f
            }
            wanderState = PenguinAnimState.WALKING
            val steps = (dist / 1.4f).toInt().coerceIn(18, 65)
            val startX = wanderOffsetXDp
            for (s in 1..steps) {
                if (interactionState != null) break
                wanderOffsetXDp = startX + (targetX - startX) * (s.toFloat() / steps)
                delay(28L)
            }
            wanderState = null
        }
    }

    val turnScaleX by animateFloatAsState(
        targetValue = if (facingLeft) -1f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "penguinTurnFlip"
    )
    val animatedWanderX by animateFloatAsState(
        targetValue = wanderOffsetXDp,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.GENTLE, quietMode = quiet),
        label = "penguinWanderX"
    )
    val animatedHopY by animateFloatAsState(
        targetValue = turnHopYDp,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quiet),
        label = "penguinHopY"
    )

    val currentPose = remember(animTimeSec, activeState, prevState, stateSwitchTimeSec, allowsMotion) {
        if (!allowsMotion) {
            SkeletonClipEvaluator.staticPose(activeState)
        } else {
            val evaluated = SkeletonClipEvaluator.evaluate(activeState, animTimeSec)
            val blended = if (stateSwitchTimeSec >= 0.0 && (animTimeSec - stateSwitchTimeSec) < 0.30) {
                val p = (animTimeSec - stateSwitchTimeSec) / 0.30
                val fromPose = SkeletonClipEvaluator.evaluate(prevState, animTimeSec)
                SkeletonClipEvaluator.blend(fromPose, evaluated, p)
            } else {
                evaluated
            }
            springState.apply(blended)
        }
    }

    fun spawnParticle(key: String) {
        if (quiet) return
        val jitter = Random.nextFloat() * 36f - 18f
        particles += FloatingPenguinParticle(assetKey = key, startOffsetX = jitter)
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .offset(
                x = animatedWanderX.dp + with(density) { dragOffsetPx.x.toDp() },
                y = animatedHopY.dp + with(density) { dragOffsetPx.y.toDp() }
            )
            .pointerInput(allowDrag, resolvedTier, onTap, onPetTick, onDrop) {
                val liftDyThreshold = -24.dp.toPx()
                val liftDistThreshold = 54.dp.toPx()
                val tapSlop = 10.dp.toPx()

                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val startPos = down.position
                    var lastPos = startPos
                    var moved = false
                    var lifted = false
                    var lastPetHapticMs = 0L
                    var lastPetCallbackMs = 0L
                    var lastParticleMs = 0L

                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) {
                            change.consume()
                            break
                        }
                        val pos = change.position
                        val totalDelta = pos - startPos
                        val stepDelta = pos - lastPos
                        lastPos = pos

                        if (!moved && hypot(totalDelta.x, totalDelta.y) > tapSlop) {
                            moved = true
                        }
                        if (moved) {
                            change.consume()
                            val normX = ((pos.x / size.toPx()) - 0.5) * 2.0
                            val normY = ((pos.y / size.toPx()) - 0.5) * 2.0
                            gazeTarget = RigPoint(normX.coerceIn(-1.0, 1.0), normY.coerceIn(-1.0, 1.0))
                            horizAccel = (stepDelta.x / 18.0).coerceIn(-2.5, 2.5)
                            vertAccel = (stepDelta.y / 18.0).coerceIn(-2.5, 2.5)

                            if (allowDrag && (lifted || totalDelta.y < liftDyThreshold || hypot(totalDelta.x, totalDelta.y) > liftDistThreshold)) {
                                lifted = true
                                interactionState = PenguinAnimState.DRAGGED_DANGLE
                                dragOffsetPx = totalDelta
                            } else {
                                interactionState = PenguinAnimState.PETTED_BLISS
                                val now = System.currentTimeMillis()
                                if (now - lastPetHapticMs >= 260L) {
                                    lastPetHapticMs = now
                                    PeelHaptics.petPurr(context)
                                }
                                if (now - lastPetCallbackMs >= 1150L) {
                                    lastPetCallbackMs = now
                                    SoundPlayer.play(EditorSFX.PENGUIN_CHIRP)
                                    onPetTick?.invoke()
                                }
                                if (now - lastParticleMs >= 360L) {
                                    lastParticleMs = now
                                    val pKey = if (resolvedTier == PenguinFullnessTier.ENERGIZED) {
                                        "stk_deco_gold_star"
                                    } else {
                                        "stk_deco_coral_heart"
                                    }
                                    spawnParticle(pKey)
                                }
                            }
                        }
                    }

                    gazeTarget = RigPoint.zero
                    if (!moved) {
                        PeelHaptics.soft(context, 0.65f)
                        if (resolvedTier == PenguinFullnessTier.HUNGRY) {
                            interactionState = PenguinAnimState.HUNGRY_PLEAD
                            spawnParticle("stk_food_dried_fish")
                            scope.launch {
                                delay(900L)
                                if (interactionState == PenguinAnimState.HUNGRY_PLEAD) {
                                    interactionState = null
                                }
                            }
                        } else {
                            interactionState = PenguinAnimState.HAPPY_BOUNCE
                            springState.triggerSquashImpulse(-1.9)
                            SoundPlayer.play(EditorSFX.PENGUIN_CHIRP)
                            spawnParticle("stk_deco_coral_heart")
                            spawnParticle("stk_deco_gold_star")
                            scope.launch {
                                delay(950L)
                                if (interactionState == PenguinAnimState.HAPPY_BOUNCE) {
                                    interactionState = null
                                }
                            }
                        }
                        onTap?.invoke()
                    } else if (lifted) {
                        dragOffsetPx = Offset.Zero
                        springState.triggerSquashImpulse(-2.4)
                        PeelHaptics.soft(context, 0.8f)
                        interactionState = null
                        onDrop?.invoke()
                    } else {
                        interactionState = null
                    }
                }
            }
    ) {
        PenguinRigView(
            pose = currentPose,
            state = activeState,
            outfitSlots = resolvedOutfits,
            stage = resolvedStage,
            size = size,
            turnScaleX = turnScaleX,
            showGroundShadow = showGroundShadow,
            propOverride = propOverride
        )

        for (particle in particles.toList()) {
            FloatingParticleItem(
                particle = particle,
                onFinished = { particles.remove(particle) },
                modifier = Modifier.align(Alignment.TopCenter)
            )
        }

        if (!speechBubble.isNullOrBlank()) {
            PenguinStorySpeechBubble(
                text = speechBubble,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .offset(y = -(size * 0.24f))
            )
        }
    }
}

@Composable
private fun FloatingParticleItem(
    particle: FloatingPenguinParticle,
    onFinished: () -> Unit,
    modifier: Modifier = Modifier
) {
    val progress = remember(particle.id) { Animatable(0f) }
    val colors = Palette.current
    LaunchedEffect(particle.id) {
        progress.animateTo(1f, PeelMotion.peel())
        onFinished()
    }
    val p = progress.value
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .offset(x = particle.startOffsetX.dp, y = (-48f * p).dp)
            .size(26.dp)
            .graphicsLayer { alpha = (1f - p).coerceIn(0f, 1f) }
            .clip(CircleShape)
            .background(colors.paperCream.copy(alpha = 0.86f))
    ) {
        StickerArtwork(assetKey = particle.assetKey, size = 18.dp)
    }
}

@Composable
fun PenguinStorySpeechBubble(
    text: String,
    modifier: Modifier = Modifier,
    maxWidth: Dp = 236.dp
) {
    val colors = Palette.current
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = modifier.widthIn(max = maxWidth)
    ) {
        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(16.dp))
                .background(colors.paperCream.copy(alpha = 0.97f))
                .border(BorderStroke(1.2.dp, colors.ink.copy(alpha = 0.55f)), RoundedCornerShape(16.dp))
                .padding(horizontal = 13.dp, vertical = 7.dp)
        ) {
            Text(
                text = text,
                style = PeelTypography.bubbleText,
                color = colors.ink,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
        Canvas(modifier = Modifier.size(width = 12.dp, height = 7.dp)) {
            val tail = Path().apply {
                moveTo(0f, 0f)
                lineTo(size.width * 0.5f, size.height)
                lineTo(size.width, 0f)
                close()
            }
            drawPath(path = tail, color = colors.paperCream.copy(alpha = 0.97f))
            val outline = Path().apply {
                moveTo(0f, 0f)
                lineTo(size.width * 0.5f, size.height)
                lineTo(size.width, 0f)
            }
            drawPath(
                path = outline,
                color = colors.ink.copy(alpha = 0.55f),
                style = Stroke(width = 1.2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
            )
        }
    }
}

@Composable
fun PenguinAvatar(
    penguinState: PenguinState,
    state: PenguinAnimState = PenguinAnimState.IDLE,
    size: Dp = 140.dp,
    animated: Boolean = false,
    propOverride: PenguinRigPropOverride? = null,
    modifier: Modifier = Modifier
) {
    if (animated) {
        InteractivePenguinView(
            penguinState = penguinState,
            baseState = state,
            size = size,
            animated = true,
            allowDrag = false,
            allowWander = false,
            showGroundShadow = size >= 64.dp,
            propOverride = propOverride,
            modifier = modifier
        )
    } else {
        val stage = PenguinLeveling.progress(penguinState.clampedAffectionXP).stage
        val pose = remember(state) { SkeletonClipEvaluator.staticPose(state) }
        PenguinRigView(
            pose = pose,
            state = state,
            outfitSlots = penguinState.outfit,
            stage = stage,
            size = size,
            showGroundShadow = size >= 64.dp,
            propOverride = propOverride,
            modifier = modifier
        )
    }
}

enum class PenguinCompanionActivity(val animState: PenguinAnimState, val speechKey: String) {
    IDLE(PenguinAnimState.WRITING, "penguin.companion.idle"),
    TYPING(PenguinAnimState.WRITING, "penguin.companion.typing"),
    PAUSED(PenguinAnimState.IDLE, "penguin.companion.paused"),
    STICKER_ADDED(PenguinAnimState.HAPPY_BOUNCE, "penguin.companion.sticker"),
    SAVED(PenguinAnimState.HAPPY_BOUNCE, "penguin.companion.saved")
}

@Composable
fun PenguinCompanionView(
    penguinState: PenguinState,
    activity: PenguinCompanionActivity,
    size: Dp = 78.dp,
    showBubbleInitially: Boolean = false,
    modifier: Modifier = Modifier
) {
    val lang = LocalLanguageCode.current
    var showBubble by remember(showBubbleInitially) { mutableStateOf(showBubbleInitially) }
    val prop = if (activity == PenguinCompanionActivity.IDLE || activity == PenguinCompanionActivity.TYPING) {
        PenguinRigPropOverride.writing
    } else {
        null
    }

    InteractivePenguinView(
        penguinState = penguinState,
        baseState = activity.animState,
        size = size,
        showGroundShadow = false,
        propOverride = prop,
        speechBubble = if (showBubble) L10n.text(activity.speechKey, lang) else null,
        onTap = { showBubble = !showBubble },
        modifier = modifier
    )
}
