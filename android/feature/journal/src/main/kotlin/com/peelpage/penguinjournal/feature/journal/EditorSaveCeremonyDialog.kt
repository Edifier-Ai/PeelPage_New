package com.peelpage.penguinjournal.feature.journal

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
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
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinAvatar
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

@Composable
internal fun PagePeelOpenContainer(
    quietMode: Boolean,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit
) {
    val context = LocalContext.current
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val skipMotion = reduceMotion || quietMode
    val progress = remember { Animatable(if (skipMotion) 1f else 0f) }

    LaunchedEffect(skipMotion) {
        if (!skipMotion) {
            PeelHaptics.soft(context, 0.6f)
            progress.animateTo(1f, PeelMotion.peel())
        }
    }

    val p = progress.value
    Box(
        modifier = modifier.graphicsLayer {
            transformOrigin = TransformOrigin(0f, 0.5f)
            rotationY = -12f * (1f - p)
            val s = 0.96f + 0.04f * p
            scaleX = s
            scaleY = s
            alpha = 0.86f + 0.14f * p
            cameraDistance = 14f * density
        }
    ) {
        content()
    }
}

@Composable
internal fun EditorSaveCeremonyDialog(
    moodStickerId: String,
    fishEarned: Int,
    shortEntryTopUpHint: Int = 0,
    claimableRewardCount: Int = 0,
    isRemotePending: Boolean,
    penguinNote: String?,
    penguinState: PenguinState,
    quietMode: Boolean,
    lang: String,
    onOpenQuests: (() -> Unit)? = null,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val flight = LocalFlightController.current
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val skipMotion = reduceMotion || quietMode

    var cardVisible by remember { mutableStateOf(skipMotion) }
    var stampLanded by remember { mutableStateOf(skipMotion) }
    var ringExpanded by remember { mutableStateOf(false) }
    var sparklesOut by remember { mutableStateOf(false) }
    var fishArrived by remember { mutableStateOf(skipMotion) }

    LaunchedEffect(Unit) {
        if (skipMotion) {
            if (!quietMode) {
                SoundPlayer.play(EditorSFX.STAMP)
                PeelHaptics.solid(context, 0.9f)
            }
            return@LaunchedEffect
        }
        cardVisible = true
        delay(90L)
        SoundPlayer.play(EditorSFX.STAMP)
        PeelHaptics.solid(context, 0.92f)
        stampLanded = true
        ringExpanded = true
        sparklesOut = true

        if (fishEarned > 0) {
            delay(210L)
            SoundPlayer.play(EditorSFX.CHIME)
            PeelHaptics.celebrate(context)
            fishArrived = true
        }
    }

    fun finishCeremony() {
        if (fishEarned > 0) {
            val coins = (fishEarned / 10).coerceIn(1, 4)
            flight.launchFish(
                fromAnchor = FlightAnchorID.DOCK_COMPOSE,
                toAnchor = FlightAnchorID.FISH_CHIP,
                count = coins
            )
        }
        onDismiss()
    }

    val cardScale by animateFloatAsState(
        targetValue = if (cardVisible) 1f else 0.90f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = skipMotion),
        label = "ceremonyCardScale"
    )
    val cardAlpha by animateFloatAsState(
        targetValue = if (cardVisible) 1f else 0f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = skipMotion),
        label = "ceremonyCardAlpha"
    )

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .fillMaxSize()
            .background(colors.ink.copy(alpha = 0.32f * cardAlpha))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = { finishCeremony() }
            )
            .padding(horizontal = 20.dp)
    ) {
        Box(
            modifier = Modifier
                .widthIn(max = 336.dp)
                .graphicsLayer {
                    scaleX = cardScale
                    scaleY = cardScale
                    alpha = cardAlpha
                }
                .pointerInput(Unit) {
                    detectTapGestures(onTap = {})
                }
                .padding(top = 12.dp)
        ) {
            DeckledPaperCard(
                seed = 73,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(top = 26.dp, start = 22.dp, end = 22.dp, bottom = 22.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        CeremonyWaxStampHero(
                            moodStickerId = moodStickerId,
                            stampLanded = stampLanded,
                            ringExpanded = ringExpanded,
                            sparklesOut = sparklesOut,
                            skipMotion = skipMotion
                        )
                        PenguinAvatar(
                            penguinState = penguinState,
                            state = PenguinAnimState.HAPPY_BOUNCE,
                            size = 102.dp,
                            animated = true
                        )
                    }

                    Text(
                        text = L10n.text("editor.ceremony.stamped", lang),
                        style = PeelTypography.pageTitle,
                        color = colors.ink,
                        textAlign = TextAlign.Center
                    )

                    if (fishEarned > 0) {
                        CeremonyFishRewardBadge(
                            fishEarned = fishEarned,
                            isRemotePending = isRemotePending,
                            fishArrived = fishArrived,
                            skipMotion = skipMotion,
                            lang = lang
                        )
                    }

                    if (shortEntryTopUpHint > 0) {
                        Text(
                            text = L10n.format("editor.checkin.topUpHint", lang, shortEntryTopUpHint),
                            style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary,
                            textAlign = TextAlign.Center
                        )
                    }

                    if (!penguinNote.isNullOrBlank()) {
                        CeremonyPenguinAiNoteCard(
                            note = penguinNote,
                            lang = lang
                        )
                    }

                    if (claimableRewardCount > 0 && onOpenQuests != null) {
                        StitchedPillButton(
                            text = L10n.format("ceremony.claimRewards", lang, claimableRewardCount),
                            onClick = {
                                if (fishEarned > 0) {
                                    val coins = (fishEarned / 10).coerceIn(1, 4)
                                    flight.launchFish(
                                        fromAnchor = FlightAnchorID.DOCK_COMPOSE,
                                        toAnchor = FlightAnchorID.FISH_CHIP,
                                        count = coins
                                    )
                                }
                                onOpenQuests()
                            },
                            role = StitchedPillRole.SAGE,
                            compact = true,
                            fullWidth = true,
                            trailingSticker = UIStickerAsset.BADGE_STREAK.key
                        )
                    }

                    StitchedPillButton(
                        text = L10n.text("common.done", lang),
                        onClick = { finishCeremony() },
                        role = StitchedPillRole.PRIMARY,
                        fullWidth = true
                    )
                }
            }

            WashiTapeStrip(
                style = WashiTapeStyle.LAVENDER,
                width = 106.dp,
                height = 22.dp,
                rotationDegrees = -2.2f,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .offset(y = (-11).dp)
            )
        }
    }
}

@Composable
private fun CeremonyWaxStampHero(
    moodStickerId: String,
    stampLanded: Boolean,
    ringExpanded: Boolean,
    sparklesOut: Boolean,
    skipMotion: Boolean
) {
    val colors = Palette.current
    val stampScale by animateFloatAsState(
        targetValue = if (stampLanded) 1.0f else 1.72f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = skipMotion),
        label = "stampScale"
    )
    val stampRot by animateFloatAsState(
        targetValue = if (stampLanded) -6f else -22f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = skipMotion),
        label = "stampRot"
    )
    val stampAlpha by animateFloatAsState(
        targetValue = if (stampLanded) 1.0f else 0.12f,
        animationSpec = tween(durationMillis = 180),
        label = "stampAlpha"
    )
    val ringScale by animateFloatAsState(
        targetValue = if (ringExpanded) 1.52f else 0.72f,
        animationSpec = tween(durationMillis = 450),
        label = "ringScale"
    )
    val ringAlpha by animateFloatAsState(
        targetValue = if (ringExpanded) 0f else 0.55f,
        animationSpec = tween(durationMillis = 450),
        label = "ringAlpha"
    )
    val sparkleProgress by animateFloatAsState(
        targetValue = if (sparklesOut) 1f else 0f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = skipMotion),
        label = "sparkleProg"
    )

    val moodTint = colors.byTokenName(MoodCatalog.colorName(moodStickerId))
    val sparklePalette = listOf(
        colors.fish,
        colors.coral,
        colors.lavender,
        colors.waxSage,
        colors.cottageGlow
    )

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier.size(112.dp)
    ) {
        if (!skipMotion) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val cx = size.width * 0.5f
                val cy = size.height * 0.5f
                drawCircle(
                    color = colors.coral.copy(alpha = ringAlpha),
                    radius = 48.dp.toPx() * ringScale,
                    center = Offset(cx, cy),
                    style = Stroke(width = 2.5.dp.toPx())
                )

                for (index in 0 until 10) {
                    val angle = (index.toDouble() / 10.0) * PI * 2.0 + 0.25
                    val targetR = if (index % 2 == 0) 56.dp.toPx() else 46.dp.toPx()
                    val curR = 12.dp.toPx() + (targetR - 12.dp.toPx()) * sparkleProgress
                    val px = cx + (cos(angle) * curR).toFloat()
                    val py = cy + (sin(angle) * curR).toFloat()
                    val dotColor = sparklePalette[index % sparklePalette.size].copy(
                        alpha = (0.95f * sparkleProgress).coerceIn(0f, 1f)
                    )
                    if (index % 2 == 0) {
                        val star = buildFourPointStarPath(px, py, 5.5.dp.toPx() * sparkleProgress)
                        drawPath(path = star, color = dotColor, style = Fill)
                    } else {
                        drawCircle(
                            color = dotColor,
                            radius = 3.2.dp.toPx() * sparkleProgress,
                            center = Offset(px, py)
                        )
                    }
                }
            }
        }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(104.dp)
                .graphicsLayer {
                    scaleX = stampScale
                    scaleY = stampScale
                    rotationZ = stampRot
                    alpha = stampAlpha
                }
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val cx = size.width * 0.5f
                val cy = size.height * 0.5f
                val baseR = size.minDimension * 0.47f
                val sealPath = Path()
                for (i in 0..72) {
                    val a = (i.toDouble() / 72.0) * 2.0 * PI
                    val r = baseR * (1f + 0.05f * sin((a * 12.0).toFloat()))
                    val px = cx + (cos(a) * r).toFloat()
                    val py = cy + (sin(a) * r).toFloat()
                    if (i == 0) sealPath.moveTo(px, py) else sealPath.lineTo(px, py)
                }
                sealPath.close()
                drawPath(path = sealPath, color = colors.waxSage.copy(alpha = 0.24f))
                drawCircle(
                    color = moodTint.copy(alpha = 0.72f),
                    radius = 42.dp.toPx(),
                    center = Offset(cx, cy)
                )
                drawCircle(
                    color = colors.coral.copy(alpha = 0.68f),
                    radius = 46.dp.toPx(),
                    center = Offset(cx, cy),
                    style = Stroke(
                        width = 1.6.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            StickerArtwork(assetKey = moodStickerId, size = 66.dp)
        }
    }
}

private fun buildFourPointStarPath(cx: Float, cy: Float, outerR: Float): Path {
    val innerR = outerR * 0.38f
    val path = Path()
    for (i in 0 until 8) {
        val angle = (i * PI / 4.0) - (PI / 2.0)
        val r = if (i % 2 == 0) outerR else innerR
        val px = cx + (cos(angle) * r).toFloat()
        val py = cy + (sin(angle) * r).toFloat()
        if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
    }
    path.close()
    return path
}

@Composable
private fun CeremonyFishRewardBadge(
    fishEarned: Int,
    isRemotePending: Boolean,
    fishArrived: Boolean,
    skipMotion: Boolean,
    lang: String
) {
    val colors = Palette.current
    val prog by animateFloatAsState(
        targetValue = if (fishArrived) 1f else 0f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = skipMotion),
        label = "fishArrive"
    )

    Box(contentAlignment = Alignment.Center) {
        if (!skipMotion && prog < 0.99f) {
            repeat(3) { idx ->
                val startX = (idx - 1) * 34f
                val curX = startX + (-54f - startX) * prog
                val curY = (-44f - idx * 10f) * (1f - prog)
                StickerImageView(
                    asset = UIStickerAsset.BADGE_FISH_COIN,
                    size = 22.dp,
                    modifier = Modifier
                        .offset(x = curX.dp, y = curY.dp)
                        .graphicsLayer {
                            val s = 1.05f - 0.80f * prog
                            scaleX = s
                            scaleY = s
                            alpha = (1f - prog).coerceIn(0f, 1f)
                        }
                )
            }
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            val badgeScale = 0.88f + 0.12f * prog
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .graphicsLayer {
                        scaleX = badgeScale
                        scaleY = badgeScale
                    }
                    .clip(CircleShape)
                    .background(colors.butterSoft)
                    .padding(horizontal = 16.dp, vertical = 9.dp)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 26.dp)
                Text(
                    text = L10n.format("fish.gained", lang, fishEarned),
                    style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.Bold),
                    color = colors.ink
                )
            }

            if (isRemotePending) {
                Text(
                    text = L10n.text("fish.pending", lang),
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    textAlign = TextAlign.Center
                )
            }
        }
    }
}

@Composable
private fun CeremonyPenguinAiNoteCard(
    note: String,
    lang: String
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(14.dp)
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.butterSoft.copy(alpha = 0.55f))
    ) {
        Canvas(modifier = Modifier.matchParentSize()) {
            val r = 14.dp.toPx()
            drawRoundRect(
                color = colors.stitchLine.copy(alpha = 0.65f),
                cornerRadius = CornerRadius(r, r),
                style = Stroke(
                    width = 1.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                )
            )
        }
        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.padding(12.dp)
        ) {
            Text(
                text = L10n.text("editor.ai.noteTitle", lang),
                style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary
            )
            Text(
                text = note,
                style = PeelTypography.handwrittenNote,
                color = colors.ink
            )
        }
    }
}
