package com.peelpage.penguinjournal.feature.penguin

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleIcon
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleStyle
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLevelProgress
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PenguinModalSheet(
    title: String?,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    closeText: String? = null,
    content: @Composable () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas,
        contentColor = colors.ink,
        shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
        modifier = modifier
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
        ) {
            PaperGrainOverlay(opacity = 0.05f, modifier = Modifier.matchParentSize())
            Column(modifier = Modifier.fillMaxWidth()) {
                SheetTopBar(
                    title = title,
                    closeLabel = closeText ?: L10n.text("common.close", lang),
                    onClose = {
                        PeelHaptics.soft(context, 0.5f)
                        onDismiss()
                    }
                )
                content()
            }
        }
    }
}

@Composable
private fun SheetTopBar(
    title: String?,
    closeLabel: String,
    onClose: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 18.dp, vertical = 6.dp)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 36.dp)
                .clip(CircleShape)
                .background(colors.paperCream)
                .border(0.9.dp, colors.stitchLine.copy(alpha = 0.65f), CircleShape)
                .clickable(onClick = onClose)
                .padding(horizontal = 12.dp, vertical = 6.dp)
        ) {
            Text(
                text = closeLabel,
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary,
                maxLines = 1
            )
        }
        Spacer(modifier = Modifier.width(10.dp))
        if (!title.isNullOrBlank()) {
            Text(
                text = title,
                style = PeelTypography.sectionTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
        } else {
            Spacer(modifier = Modifier.weight(1f))
        }
    }
}

@Composable
internal fun <T> ScrollablePillSegmentBar(
    selection: T,
    items: List<Pair<T, String>>,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .clip(CircleShape)
            .background(colors.elevated)
            .border(0.8.dp, colors.line.copy(alpha = 0.8f), CircleShape)
            .padding(3.dp)
    ) {
        for ((value, label) in items) {
            val isSelected = value == selection
            val itemModifier = if (isSelected) {
                Modifier
                    .shadow(2.dp, CircleShape)
                    .clip(CircleShape)
                    .background(colors.paperCream)
                    .border(0.8.dp, colors.stitchLine.copy(alpha = 0.5f), CircleShape)
            } else {
                Modifier.clip(CircleShape)
            }
            Box(
                contentAlignment = Alignment.Center,
                modifier = itemModifier
                    .defaultMinSize(minHeight = 38.dp)
                    .clickable {
                        PeelHaptics.selection(context)
                        onSelect(value)
                    }
                    .padding(horizontal = 13.dp, vertical = 6.dp)
            ) {
                Text(
                    text = label,
                    style = PeelTypography.body(
                        sizeSp = 13.5f,
                        weight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium
                    ),
                    color = if (isSelected) colors.ink else colors.inkSecondary,
                    maxLines = 1
                )
            }
        }
    }
}

internal object PenguinFullnessTierStyle {
    fun barTint(tier: PenguinFullnessTier, colors: PeelColors): Color = when (tier) {
        PenguinFullnessTier.HUNGRY -> colors.coral
        PenguinFullnessTier.PECKISH -> colors.fish
        PenguinFullnessTier.COZY -> colors.waxSage
        PenguinFullnessTier.ENERGIZED -> colors.waxSage
    }

    fun dotTint(tier: PenguinFullnessTier, colors: PeelColors): Color = when (tier) {
        PenguinFullnessTier.HUNGRY -> colors.coral
        PenguinFullnessTier.PECKISH -> colors.fish
        PenguinFullnessTier.COZY -> colors.waxSage
        PenguinFullnessTier.ENERGIZED -> colors.fish
    }

    fun badgeFill(tier: PenguinFullnessTier, colors: PeelColors): Color = when (tier) {
        PenguinFullnessTier.HUNGRY -> colors.coral.copy(alpha = 0.22f)
        PenguinFullnessTier.PECKISH -> colors.butterSoft.copy(alpha = 0.95f)
        PenguinFullnessTier.COZY -> colors.sageSoft.copy(alpha = 0.95f)
        PenguinFullnessTier.ENERGIZED -> colors.butterSoft
    }

    fun badgeStroke(tier: PenguinFullnessTier, colors: PeelColors): Color = when (tier) {
        PenguinFullnessTier.HUNGRY -> colors.coral.copy(alpha = 0.72f)
        PenguinFullnessTier.PECKISH -> colors.fish.copy(alpha = 0.62f)
        PenguinFullnessTier.COZY -> colors.waxSage.copy(alpha = 0.58f)
        PenguinFullnessTier.ENERGIZED -> Color(0xFFD69E38).copy(alpha = 0.82f)
    }
}

@Composable
internal fun MiniStationeryProgressBar(
    fraction: Double,
    tint: Color,
    modifier: Modifier = Modifier,
    useEnergizedGradient: Boolean = false,
    height: Dp = 6.5.dp
) {
    val colors = Palette.current
    val quiet = LocalQuietMode.current
    val clamped = fraction.toFloat().coerceIn(0f, 1f)
    val animatedFrac by animateFloatAsState(
        targetValue = clamped,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quiet),
        label = "stationeryProgress"
    )
    val isPlump = height >= 8.dp
    val inset = if (isPlump) 1.15.dp else 0.dp
    val trackAlpha = if (colors.isDark) {
        if (isPlump) 0.26f else 0.18f
    } else {
        if (isPlump) 0.095f else 0.11f
    }
    val brush = if (useEnergizedGradient) {
        Brush.horizontalGradient(listOf(colors.waxSage, Color(0xFFE3AB42)))
    } else {
        Brush.horizontalGradient(listOf(tint.copy(alpha = 0.88f), tint))
    }

    BoxWithConstraints(
        contentAlignment = Alignment.CenterStart,
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .clip(CircleShape)
            .background(colors.ink.copy(alpha = trackAlpha))
            .then(
                if (isPlump) {
                    Modifier.border(
                        width = 0.85.dp,
                        color = colors.woodDark.copy(alpha = if (colors.isDark) 0.34f else 0.25f),
                        shape = CircleShape
                    )
                } else {
                    Modifier
                }
            )
    ) {
        val innerMaxW = (maxWidth - inset * 2).coerceAtLeast(0.dp)
        val innerH = (height - inset * 2).coerceAtLeast(3.dp)
        val minPillW = if (isPlump) minOf(innerMaxW, innerH * 1.55f) else minOf(innerMaxW, innerH)
        val fillW = if (animatedFrac <= 0f) 0.dp else maxOf(minPillW, innerMaxW * animatedFrac)

        if (fillW > 0.dp) {
            ProgressFillBar(
                fillWidth = minOf(innerMaxW, fillW),
                innerHeight = innerH,
                inset = inset,
                isPlump = isPlump,
                isDark = colors.isDark,
                brush = brush
            )
        }
    }
}

@Composable
private fun ProgressFillBar(
    fillWidth: Dp,
    innerHeight: Dp,
    inset: Dp,
    isPlump: Boolean,
    isDark: Boolean,
    brush: Brush
) {
    Box(
        modifier = Modifier
            .padding(start = inset)
            .size(width = fillWidth, height = innerHeight)
            .clip(CircleShape)
            .background(brush)
    ) {
        if (isPlump) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 2.5.dp, vertical = 0.9.dp)
                    .height(maxOf(1.8.dp, innerHeight * 0.28f))
                    .clip(CircleShape)
                    .background(Color.White.copy(alpha = if (isDark) 0.24f else 0.38f))
            )
        }
    }
}

@Composable
internal fun PenguinTierPillBadge(
    tier: PenguinFullnessTier,
    modifier: Modifier = Modifier,
    compact: Boolean = false
) {
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val fg = if (tier == PenguinFullnessTier.ENERGIZED && !colors.isDark) {
        Color(0xFF573812)
    } else {
        colors.ink
    }
    val bgBrush = if (tier == PenguinFullnessTier.ENERGIZED && !colors.isDark) {
        Brush.verticalGradient(listOf(Color(0xFFFFF4D0), Color(0xFFF7E3A8)))
    } else {
        val solid = PenguinFullnessTierStyle.badgeFill(tier, colors)
        Brush.verticalGradient(listOf(solid, solid))
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        modifier = modifier
            .clip(CircleShape)
            .background(bgBrush)
            .border(1.dp, PenguinFullnessTierStyle.badgeStroke(tier, colors), CircleShape)
            .padding(
                horizontal = if (compact) 8.dp else 10.dp,
                vertical = if (compact) 3.dp else 4.5.dp
            )
    ) {
        if (tier == PenguinFullnessTier.ENERGIZED) {
            StationerySparkleIcon(
                style = StationerySparkleStyle.GOLD,
                size = if (compact) 11.5.dp else 13.dp
            )
        } else {
            val dotSize = if (compact) 6.5.dp else 7.5.dp
            Box(
                modifier = Modifier
                    .size(dotSize)
                    .clip(CircleShape)
                    .background(PenguinFullnessTierStyle.dotTint(tier, colors))
                    .border(0.75.dp, colors.woodWalnut.copy(alpha = 0.28f), CircleShape)
            )
        }
        Text(
            text = L10n.text(tier.titleKey, lang),
            style = PeelTypography.body(sizeSp = if (compact) 11f else 12f, weight = FontWeight.Bold),
            color = fg,
            maxLines = 1
        )
    }
}

@Composable
internal fun CottageLevelWaxSeal(
    levelText: String,
    tier: PenguinFullnessTier,
    size: Dp = 38.dp,
    modifier: Modifier = Modifier
) {
    val topColor = if (tier == PenguinFullnessTier.HUNGRY) Color(0xFFDC7869) else Color(0xFF8FB385)
    val bottomColor = if (tier == PenguinFullnessTier.HUNGRY) Color(0xFFAB4F42) else Color(0xFF5E8259)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier.size(size)
    ) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val cx = this.size.width * 0.5f
            val cy = this.size.height * 0.5f
            val baseR = this.size.minDimension * 0.455f
            val lobes = 12
            val samples = 72
            val path = Path()
            for (i in 0..samples) {
                val angle = (i.toDouble() / samples) * 2.0 * PI
                val r = baseR * (1f + 0.052f * sin((angle * lobes).toFloat()))
                val px = cx + (cos(angle) * r).toFloat()
                val py = cy + (sin(angle) * r).toFloat()
                if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
            }
            path.close()
            drawPath(
                path = path,
                brush = Brush.linearGradient(
                    colors = listOf(topColor, bottomColor),
                    start = Offset.Zero,
                    end = Offset(this.size.width, this.size.height)
                )
            )
            drawPath(
                path = path,
                brush = Brush.radialGradient(
                    colors = listOf(Color.White.copy(alpha = 0.26f), Color.Transparent),
                    center = Offset(this.size.width * 0.30f, this.size.height * 0.26f),
                    radius = this.size.minDimension * 0.48f
                )
            )
            drawPath(
                path = path,
                color = Color.Black.copy(alpha = 0.18f),
                style = Stroke(width = 0.9.dp.toPx())
            )
            drawCircle(
                color = Color.White.copy(alpha = 0.42f),
                radius = this.size.minDimension * 0.365f,
                center = Offset(cx, cy),
                style = Stroke(width = 1.1.dp.toPx())
            )
        }
        Text(
            text = levelText,
            style = PeelTypography.body(sizeSp = size.value * 0.31f, weight = FontWeight.Bold),
            color = Color(0xFFFDFAF3),
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 3.dp)
        )
    }
}

@Composable
internal fun CottageCompanionStatusCard(
    progress: PenguinLevelProgress,
    hunger: Int,
    tier: PenguinFullnessTier,
    isCompactWidth: Boolean,
    onOpenProfile: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val quiet = LocalQuietMode.current
    val reduceMotion = PeelMotion.isSystemReduceMotionEnabled(context)
    val shouldPulse = tier == PenguinFullnessTier.HUNGRY && PeelMotion.allowsAmbientMotion(reduceMotion, quiet)

    val pulseAlpha = if (shouldPulse) {
        val transition = rememberInfiniteTransition(label = "hungryTierPulse")
        val anim by transition.animateFloat(
            initialValue = 1f,
            targetValue = 0.72f,
            animationSpec = infiniteRepeatable(tween(1050), RepeatMode.Reverse),
            label = "hungryAlpha"
        )
        anim
    } else {
        1f
    }

    val surfaceFill = if (colors.isDark) Color(0xF52A2724) else Color(0xFAFDFAF1)
    val stitchColor = if (colors.isDark) colors.woodDark.copy(alpha = 0.36f) else Color(0x708F6E4D)
    val outerBorder = when (tier) {
        PenguinFullnessTier.HUNGRY -> colors.coral.copy(alpha = 0.80f)
        PenguinFullnessTier.ENERGIZED -> if (colors.isDark) colors.fish.copy(alpha = 0.62f) else Color(0x8F94662E)
        PenguinFullnessTier.PECKISH, PenguinFullnessTier.COZY ->
            if (colors.isDark) colors.woodDark.copy(alpha = 0.48f) else Color(0x7A755233)
    }
    val shape = RoundedCornerShape(20.dp)
    val a11yLabel = L10n.text("cottage.a11y.statusPill", lang)

    Box(modifier = modifier.padding(top = 3.dp)) {
        StatusCardBody(
            progress = progress,
            hunger = hunger,
            tier = tier,
            isCompactWidth = isCompactWidth,
            pulseAlpha = pulseAlpha,
            surfaceFill = surfaceFill,
            stitchColor = stitchColor,
            outerBorder = outerBorder,
            shape = shape,
            a11yLabel = a11yLabel,
            onClick = {
                PeelHaptics.selection(context)
                onOpenProfile()
            }
        )
        WashiTapeStrip(
            style = if (tier == PenguinFullnessTier.HUNGRY) WashiTapeStyle.CORAL else WashiTapeStyle.SAGE_GRID,
            width = 58.dp,
            height = 13.5.dp,
            rotationDegrees = -2.2f,
            alphaOverride = if (colors.isDark) 0.72f else 0.80f,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = 20.dp, y = (-5.5).dp)
        )
    }
}

@Composable
private fun BoxScope.StatusCardBody(
    progress: PenguinLevelProgress,
    hunger: Int,
    tier: PenguinFullnessTier,
    isCompactWidth: Boolean,
    pulseAlpha: Float,
    surfaceFill: Color,
    stitchColor: Color,
    outerBorder: Color,
    shape: RoundedCornerShape,
    a11yLabel: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val lang = LocalLanguageCode.current

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .shadow(6.dp, shape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(shape)
            .background(surfaceFill)
            .border(BorderStroke(1.5.dp, outerBorder), shape)
            .drawWithContent {
                drawContent()
                val inset = 4.5.dp.toPx()
                val r = 15.5.dp.toPx()
                drawRoundRect(
                    color = stitchColor,
                    topLeft = Offset(inset, inset),
                    size = Size(max(1f, size.width - inset * 2f), max(1f, size.height - inset * 2f)),
                    cornerRadius = CornerRadius(r, r),
                    style = Stroke(
                        width = 1.15.dp.toPx(),
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.5.dp.toPx(), 3.2.dp.toPx()))
                    )
                )
            }
            .semantics {
                role = Role.Button
                contentDescription = a11yLabel
            }
            .clickable(onClick = onClick)
    ) {
        PaperGrainOverlay(opacity = 0.048f, seed = 29L, modifier = Modifier.matchParentSize())
        Column(
            verticalArrangement = Arrangement.spacedBy(9.dp),
            modifier = Modifier.padding(
                horizontal = if (isCompactWidth) 13.dp else 15.dp,
                vertical = 11.5.dp
            )
        ) {
            StatusHeaderRow(progress = progress, tier = tier, isCompactWidth = isCompactWidth, pulseAlpha = pulseAlpha)
            StatusMetricsGrid(progress = progress, hunger = hunger, tier = tier, isCompactWidth = isCompactWidth, lang = lang)
        }
    }
}

@Composable
private fun StatusHeaderRow(
    progress: PenguinLevelProgress,
    tier: PenguinFullnessTier,
    isCompactWidth: Boolean,
    pulseAlpha: Float
) {
    val colors = Palette.current
    val lang = LocalLanguageCode.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(if (isCompactWidth) 7.5.dp else 9.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        CottageLevelWaxSeal(
            levelText = L10n.format("penguin.level", lang, progress.level),
            tier = tier,
            size = if (isCompactWidth) 36.dp else 38.dp
        )
        Text(
            text = L10n.text(progress.stage.titleKey, lang),
            style = PeelTypography.body(sizeSp = if (isCompactWidth) 15.5f else 16.5f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        PenguinTierPillBadge(
            tier = tier,
            compact = false,
            modifier = Modifier.graphicsLayer { alpha = pulseAlpha }
        )
        Spacer(modifier = Modifier.weight(1f))
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(26.dp)
                .clip(CircleShape)
                .background(colors.ink.copy(alpha = if (colors.isDark) 0.14f else 0.06f))
                .border(0.9.dp, colors.woodDark.copy(alpha = if (colors.isDark) 0.36f else 0.28f), CircleShape)
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = colors.inkSecondary,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun StatusMetricsGrid(
    progress: PenguinLevelProgress,
    hunger: Int,
    tier: PenguinFullnessTier,
    isCompactWidth: Boolean,
    lang: String
) {
    val colors = Palette.current
    val labelWidth = if (isCompactWidth) 76.dp else 84.dp
    val spacing = if (isCompactWidth) 8.dp else 10.dp

    Column(verticalArrangement = Arrangement.spacedBy(7.5.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(spacing),
            modifier = Modifier.fillMaxWidth()
        ) {
            MetricLeadingLabel(
                assetKey = UIStickerAsset.BADGE_FISH_COIN.key,
                title = L10n.text("penguin.hunger.label", lang),
                isCompactWidth = isCompactWidth,
                modifier = Modifier.width(labelWidth)
            )
            MiniStationeryProgressBar(
                fraction = hunger.toDouble() / 100.0,
                tint = PenguinFullnessTierStyle.barTint(tier, colors),
                useEnergizedGradient = tier == PenguinFullnessTier.ENERGIZED,
                height = 10.dp,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = "$hunger/100",
                style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.Bold),
                color = if (tier == PenguinFullnessTier.HUNGRY) colors.coral else colors.ink.copy(alpha = 0.84f),
                maxLines = 1
            )
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(spacing),
            modifier = Modifier.fillMaxWidth()
        ) {
            MetricLeadingLabel(
                assetKey = "stk_deco_coral_heart",
                title = L10n.text("penguin.affection.label", lang),
                isCompactWidth = isCompactWidth,
                modifier = Modifier.width(labelWidth)
            )
            MiniStationeryProgressBar(
                fraction = progress.fraction,
                tint = colors.lavender,
                height = 10.dp,
                modifier = Modifier.weight(1f)
            )
            BondTrailingText(progress = progress, lang = lang)
        }
    }
}

@Composable
private fun MetricLeadingLabel(
    assetKey: String,
    title: String,
    isCompactWidth: Boolean,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        modifier = modifier
    ) {
        StickerArtwork(assetKey = assetKey, size = 17.dp)
        Text(
            text = title,
            style = PeelTypography.body(sizeSp = if (isCompactWidth) 12.5f else 13f, weight = FontWeight.Bold),
            color = colors.ink.copy(alpha = 0.88f),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun BondTrailingText(progress: PenguinLevelProgress, lang: String) {
    val colors = Palette.current
    when {
        progress.level >= PenguinLeveling.MAX_LEVEL -> {
            Text(
                text = L10n.text("penguin.level.max", lang),
                style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.Bold),
                color = colors.inkSecondary,
                maxLines = 1
            )
        }
        progress.isCloseToLevelUp -> {
            Text(
                text = L10n.format("penguin.bond.nearNextShort", lang, progress.remainingXP, progress.level + 1),
                style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.Bold),
                color = colors.lavender,
                maxLines = 1
            )
        }
        else -> {
            Text(
                text = "${progress.currentInLevel}/${progress.neededForNext}",
                style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.Bold),
                color = colors.ink.copy(alpha = 0.84f),
                maxLines = 1
            )
        }
    }
}
