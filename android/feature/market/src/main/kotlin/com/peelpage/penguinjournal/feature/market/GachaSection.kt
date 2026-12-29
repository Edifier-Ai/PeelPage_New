package com.peelpage.penguinjournal.feature.market

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryBadge
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryKind
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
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
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.progress.GachaDrawResult
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.progress.GachaPoolEntry
import com.peelpage.penguinjournal.core.domain.progress.GachaRarity
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

private enum class CapsuleRevealPhase {
    HIDDEN,
    DROPPING,
    POPPING,
    REVEALED
}

internal fun gachaPrizeTitleKey(entry: GachaPoolEntry): String =
    "progress.gacha.item.${entry.canonicalId.removePrefix("gacha_")}"

@Composable
internal fun GachaMachineSection(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val lang = appState.languageCode
    val quietMode = appState.penguinState.quietMode
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val allowMotion = PeelMotion.allowsAmbientMotion(reduceMotion, quietMode)
    val scope = rememberCoroutineScope()

    var lastResult by remember { mutableStateOf<GachaDrawResult?>(null) }
    var revealDialogResult by remember { mutableStateOf<GachaDrawResult?>(null) }
    var showOddsSheet by remember { mutableStateOf(false) }
    var pulling by remember { mutableStateOf(false) }
    var crankAngle by remember { mutableFloatStateOf(0f) }
    var lastTickStep by remember { mutableIntStateOf(0) }
    var isCranking by remember { mutableStateOf(false) }
    var globeJiggleTarget by remember { mutableFloatStateOf(0f) }
    var capsulePhase by remember { mutableStateOf(CapsuleRevealPhase.HIDDEN) }
    val splitAnim = remember { Animatable(0f) }

    val animatedCrank by animateFloatAsState(
        targetValue = crankAngle,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, reduceMotion, quietMode),
        label = "gachaCrankAngle"
    )
    val animatedJiggle by animateFloatAsState(
        targetValue = if (allowMotion) globeJiggleTarget else 0f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, reduceMotion, quietMode),
        label = "gachaGlobeJiggle"
    )

    fun fireRatchetStep(step: Int) {
        PeelHaptics.ratchetTick(context)
        SoundPlayer.play(EditorSFX.GACHA_TICK)
        if (allowMotion) {
            globeJiggleTarget = if (step % 2 == 0) 2.4f else -2.4f
            scope.launch {
                delay(90L)
                globeJiggleTarget = 0f
            }
        }
    }

    suspend fun performDrawAndReveal() {
        val result = appStore.pullGacha()
        if (result == null) {
            pulling = false
            crankAngle = 0f
            lastTickStep = 0
            val voucherCount = appState.ownedItemQuantities["item_gacha_voucher"] ?: 0
            val pullPrice = GachaEngine.effectivePullPrice(appState.isPro)
            val insufficientFish = voucherCount <= 0 && appState.fishBalance < pullPrice
            if (insufficientFish) {
                callbacks.onRequestShortfallSheet(max(1, pullPrice - appState.fishBalance))
            } else {
                callbacks.onShowToast(
                    L10n.text("shop.offline", lang),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            }
            return
        }

        if (allowMotion) {
            splitAnim.snapTo(0f)
            capsulePhase = CapsuleRevealPhase.DROPPING
            PeelHaptics.solid(context, 0.75f)
            delay(320L)

            capsulePhase = CapsuleRevealPhase.POPPING
            PeelHaptics.celebrate(context)
            SoundPlayer.play(EditorSFX.CHIME)
            splitAnim.animateTo(1f, PeelMotion.bouncy())
            delay(140L)
        } else {
            SoundPlayer.play(EditorSFX.CHIME)
            PeelHaptics.celebrate(context)
        }

        lastResult = result
        capsulePhase = CapsuleRevealPhase.REVEALED
        revealDialogResult = result
        crankAngle = 0f
        lastTickStep = 0
        pulling = false
    }

    fun checkCanAffordPull(): Boolean {
        val voucherCount = appState.ownedItemQuantities["item_gacha_voucher"] ?: 0
        val pullPrice = GachaEngine.effectivePullPrice(appState.isPro)
        if (voucherCount > 0 || appState.fishBalance >= pullPrice) {
            return true
        }
        PeelHaptics.soft(context)
        callbacks.onRequestShortfallSheet(max(1, pullPrice - appState.fishBalance))
        return false
    }

    fun executeCrankCompletedDraw() {
        if (pulling) return
        if (!checkCanAffordPull()) {
            crankAngle = 0f
            lastTickStep = 0
            return
        }
        pulling = true
        capsulePhase = CapsuleRevealPhase.HIDDEN
        scope.launch { performDrawAndReveal() }
    }

    fun triggerTapSpin() {
        if (pulling || !checkCanAffordPull()) return
        if (!allowMotion) {
            executeCrankCompletedDraw()
            return
        }
        pulling = true
        capsulePhase = CapsuleRevealPhase.HIDDEN
        lastTickStep = 0
        scope.launch {
            for (step in 1..6) {
                crankAngle = step * 30f
                lastTickStep = step
                fireRatchetStep(step)
                delay(75L)
            }
            performDrawAndReveal()
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(18.dp),
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
    ) {
        InteractiveGachaMachineCard(
            appState = appState,
            allowMotion = allowMotion,
            pulling = pulling,
            isCranking = isCranking,
            crankAngle = animatedCrank,
            globeJiggle = animatedJiggle,
            capsulePhase = capsulePhase,
            capsuleSplit = splitAnim.value,
            onCrankDragDelta = { deltaDeg ->
                if (!pulling && deltaDeg > 0f) {
                    isCranking = true
                    val nextAngle = (crankAngle + deltaDeg * 1.12f).coerceAtMost(180f)
                    crankAngle = nextAngle
                    val step = (nextAngle / 30f).toInt()
                    if (step > lastTickStep) {
                        lastTickStep = step
                        fireRatchetStep(step)
                    }
                    if (nextAngle >= 180f) {
                        isCranking = false
                        executeCrankCompletedDraw()
                    }
                }
            },
            onCrankDragEnd = {
                isCranking = false
                if (!pulling && crankAngle < 180f) {
                    crankAngle = 0f
                    lastTickStep = 0
                }
            },
            onTapSpin = ::triggerTapSpin,
            onOpenOdds = {
                PeelHaptics.soft(context)
                showOddsSheet = true
            }
        )

        val revealedResult = lastResult
        if (revealedResult != null && capsulePhase == CapsuleRevealPhase.REVEALED) {
            GachaPrizeRevealCard(
                result = revealedResult,
                catalogItems = appState.shopItems,
                languageCode = lang
            )
        }

        GachaPrizePoolGrid(
            pool = GachaEngine.defaultPool,
            catalogItems = appState.shopItems,
            gachaOwnedIds = appState.gachaOwnedIds,
            ownedItemQuantities = appState.ownedItemQuantities,
            languageCode = lang
        )
    }

    val activeModalResult = revealDialogResult
    if (activeModalResult != null) {
        GachaPrizeRevealDialog(
            result = activeModalResult,
            catalogItems = appState.shopItems,
            languageCode = lang,
            onDismiss = { revealDialogResult = null }
        )
    }

    if (showOddsSheet) {
        GachaOddsModalSheet(
            languageCode = lang,
            onDismiss = { showOddsSheet = false }
        )
    }
}

@Composable
private fun InteractiveGachaMachineCard(
    appState: PeelAppState,
    allowMotion: Boolean,
    pulling: Boolean,
    isCranking: Boolean,
    crankAngle: Float,
    globeJiggle: Float,
    capsulePhase: CapsuleRevealPhase,
    capsuleSplit: Float,
    onCrankDragDelta: (Float) -> Unit,
    onCrankDragEnd: () -> Unit,
    onTapSpin: () -> Unit,
    onOpenOdds: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val cardShape = RoundedCornerShape(22.dp)
    val subtitle = L10n.text("progress.gacha.subtitle", lang).trim()
    val voucherCount = appState.ownedItemQuantities["item_gacha_voucher"] ?: 0
    val statusPrompt = when {
        capsulePhase == CapsuleRevealPhase.DROPPING || capsulePhase == CapsuleRevealPhase.POPPING ->
            L10n.text("gachav2.popping", lang)
        isCranking || crankAngle > 5f ->
            L10n.text("gachav2.cranking", lang)
        else ->
            L10n.text("gachav2.crankHint", lang)
    }
    val pullPrice = GachaEngine.effectivePullPrice(appState.isPro)
    val spinButtonLabel = if (voucherCount > 0) {
        "${L10n.text("shopv2.item.useVoucher", lang)} (×$voucherCount)"
    } else {
        L10n.format("gacha.pullPrice", lang, pullPrice)
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .shadow(8.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(cardShape)
            .background(colors.paperCream)
            .drawBehind {
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.85f),
                    cornerRadius = CornerRadius(22.dp.toPx(), 22.dp.toPx()),
                    style = Stroke(
                        width = 1.3.dp.toPx(),
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx()))
                    )
                )
            }
    ) {
        PaperGrainOverlay(opacity = 0.055f, seed = 0x67616368L, modifier = Modifier.matchParentSize())

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = L10n.text("gachav2.capsuleTitle", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center
                )
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .defaultMinSize(minWidth = 32.dp, minHeight = 32.dp)
                        .clip(CircleShape)
                        .clickable(onClick = onOpenOdds)
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Info,
                        contentDescription = L10n.text("gacha.odds.title", lang),
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }
            if (subtitle.isNotEmpty()) {
                Text(
                    text = subtitle,
                    style = PeelTypography.caption(),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Center
                )
            }

            GachaMachineStage(
                allowMotion = allowMotion,
                pulling = pulling,
                isCranking = isCranking,
                crankAngle = crankAngle,
                globeJiggle = globeJiggle,
                capsulePhase = capsulePhase,
                capsuleSplit = capsuleSplit,
                crankA11yLabel = L10n.text("gachav2.crankHint", lang),
                onCrankDragDelta = onCrankDragDelta,
                onCrankDragEnd = onCrankDragEnd,
                onTapSpin = onTapSpin
            )

            GachaStatusPriceRow(
                pullPrice = GachaEngine.effectivePullPrice(appState.isPro),
                statusPrompt = statusPrompt,
                languageCode = lang
            )

            val hasUnownedPrizes = remember(appState.gachaOwnedIds) {
                GachaEngine.defaultPool.any { !appState.gachaOwnedIds.contains(it.canonicalId) }
            }
            if (hasUnownedPrizes) {
                val pullsUntilPity = max(1, GachaEngine.PITY_UNOWNED_THRESHOLD - appState.gachaConsecutiveDuplicates)
                val pityText = if (pullsUntilPity <= 1) {
                    L10n.text("gacha.pityReady", lang)
                } else {
                    L10n.format("gacha.pityCounter", lang, pullsUntilPity)
                }
                Text(
                    text = pityText,
                    style = PeelTypography.caption(sizeSp = 11.5f, weight = FontWeight.SemiBold),
                    color = if (pullsUntilPity <= 1) colors.lavender else colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Center
                )
            }

            StitchedPillButton(
                text = spinButtonLabel,
                onClick = onTapSpin,
                role = StitchedPillRole.PRIMARY,
                fullWidth = true,
                enabled = !pulling
            )
        }
    }
}

@Composable
private fun GachaStatusPriceRow(
    pullPrice: Int,
    statusPrompt: String,
    languageCode: String
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.butterSoft)
                .border(BorderStroke(1.dp, colors.woodWarm.copy(alpha = 0.65f)), CircleShape)
                .padding(horizontal = 11.dp, vertical = 6.dp)
        ) {
            StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 18.dp)
            Text(
                text = L10n.format("shopv2.gachaBanner.price", languageCode, pullPrice),
                style = PeelTypography.fishDigits.copy(fontSize = 13.5.sp, fontWeight = FontWeight.Bold),
                color = colors.ink,
                maxLines = 1
            )
        }

        Text(
            text = statusPrompt,
            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
            color = colors.inkSecondary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false)
        )
    }
}

@Composable
private fun GachaMachineStage(
    allowMotion: Boolean,
    pulling: Boolean,
    isCranking: Boolean,
    crankAngle: Float,
    globeJiggle: Float,
    capsulePhase: CapsuleRevealPhase,
    capsuleSplit: Float,
    crankA11yLabel: String,
    onCrankDragDelta: (Float) -> Unit,
    onCrankDragEnd: () -> Unit,
    onTapSpin: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val machineBitmap = remember(context) { AssetBitmapCache.load(context, "obj_gacha_machine") }
    val showCapsuleOverlay = capsulePhase == CapsuleRevealPhase.DROPPING ||
        capsulePhase == CapsuleRevealPhase.POPPING

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .fillMaxWidth()
            .height(248.dp)
    ) {
        Canvas(
            modifier = Modifier
                .size(216.dp)
                .offset(y = (-22).dp)
        ) {
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(
                        colors.cottageGlow.copy(alpha = 0.45f),
                        colors.butterSoft.copy(alpha = 0.18f),
                        Color.Transparent
                    )
                )
            )
        }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.size(width = 196.dp, height = 244.dp)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(width = 152.dp, height = 244.dp)
                    .graphicsLayer {
                        rotationZ = globeJiggle
                        transformOrigin = TransformOrigin(0.5f, 1f)
                    }
            ) {
                if (machineBitmap != null) {
                    Image(
                        bitmap = machineBitmap,
                        contentDescription = null,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    StickerArtwork(assetKey = "stk_item_gacha_box", size = 152.dp)
                }
            }

            BrassCrankControl(
                allowMotion = allowMotion,
                pulling = pulling,
                isCranking = isCranking,
                crankAngle = crankAngle,
                a11yLabel = crankA11yLabel,
                onCrankDragDelta = onCrankDragDelta,
                onCrankDragEnd = onCrankDragEnd,
                onTapSpin = onTapSpin,
                modifier = Modifier.offset(x = 13.dp, y = 50.dp)
            )
        }

        if (showCapsuleOverlay) {
            GachaCapsuleDropOverlay(
                phase = capsulePhase,
                splitProgress = capsuleSplit
            )
        }
    }
}

@Composable
private fun BrassCrankControl(
    allowMotion: Boolean,
    pulling: Boolean,
    isCranking: Boolean,
    crankAngle: Float,
    a11yLabel: String,
    onCrankDragDelta: (Float) -> Unit,
    onCrankDragEnd: () -> Unit,
    onTapSpin: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val progress = (crankAngle / 180f).coerceIn(0f, 1f)
    val dialScale by animateFloatAsState(
        targetValue = if (isCranking) 1.07f else 1f,
        animationSpec = PeelMotion.snappy(),
        label = "crankDialScale"
    )
    val hintAlpha = if (allowMotion) {
        val inf = rememberInfiniteTransition(label = "crankHintPulse")
        val a by inf.animateFloat(
            initialValue = 0.45f,
            targetValue = 0.85f,
            animationSpec = infiniteRepeatable(tween(1600), RepeatMode.Reverse),
            label = "crankHintAlpha"
        )
        a
    } else {
        0.65f
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(80.dp)
            .semantics {
                role = Role.Button
                contentDescription = a11yLabel
                onClick {
                    onTapSpin()
                    true
                }
            }
            .pointerInput(pulling) {
                if (!pulling) {
                    detectClockwiseCrankDrag(
                        minRadiusPx = 8.dp.toPx(),
                        onCrankDragDelta = onCrankDragDelta,
                        onCrankDragEnd = onCrankDragEnd
                    )
                }
            }
    ) {
        CrankProgressRingsCanvas(
            progress = progress,
            showHintArc = !isCranking && !pulling && crankAngle < 2f,
            hintAlpha = hintAlpha,
            trackColor = colors.inkSecondary.copy(alpha = 0.28f),
            progressColor = colors.lavender,
            hintColor = colors.inkSecondary
        )

        BrassCrankDialGraphic(
            rotationDegrees = crankAngle - 24f,
            scale = dialScale
        )
    }
}

@Composable
private fun CrankProgressRingsCanvas(
    progress: Float,
    showHintArc: Boolean,
    hintAlpha: Float,
    trackColor: Color,
    progressColor: Color,
    hintColor: Color
) {
    Canvas(modifier = Modifier.fillMaxSize()) {
        val cx = size.width * 0.5f
        val cy = size.height * 0.5f
        val ringDiameter = 58.dp.toPx()
        val ringTopLeft = Offset(cx - ringDiameter * 0.5f, cy - ringDiameter * 0.5f)
        val ringSize = Size(ringDiameter, ringDiameter)

        drawCircle(
            color = trackColor,
            radius = ringDiameter * 0.5f,
            center = Offset(cx, cy),
            style = Stroke(
                width = 3.5.dp.toPx(),
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx()))
            )
        )

        if (progress > 0.005f) {
            drawArc(
                color = progressColor,
                startAngle = -90f,
                sweepAngle = 360f * progress,
                useCenter = false,
                topLeft = ringTopLeft,
                size = ringSize,
                style = Stroke(width = 4.dp.toPx(), cap = StrokeCap.Round)
            )
        }

        if (showHintArc) {
            val hintDiameter = 72.dp.toPx()
            val hintR = hintDiameter * 0.48f
            drawArc(
                color = hintColor.copy(alpha = hintAlpha),
                startAngle = -65f,
                sweepAngle = 93f,
                useCenter = false,
                topLeft = Offset(cx - hintR, cy - hintR),
                size = Size(hintR * 2f, hintR * 2f),
                style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round)
            )
            val endRad = 28.0 * PI / 180.0
            val tipX = cx + (cos(endRad) * hintR).toFloat()
            val tipY = cy + (sin(endRad) * hintR).toFloat()
            val arrow = Path().apply {
                moveTo(tipX - 5.dp.toPx(), tipY - 3.dp.toPx())
                lineTo(tipX, tipY)
                lineTo(tipX + 3.dp.toPx(), tipY - 5.dp.toPx())
            }
            drawPath(
                path = arrow,
                color = hintColor.copy(alpha = hintAlpha),
                style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round)
            )
        }
    }
}

@Composable
private fun BrassCrankDialGraphic(
    rotationDegrees: Float,
    scale: Float
) {
    val colors = Palette.current
    val bronzeRim = Color(0xFF573D29)
    val dialBrush = Brush.radialGradient(
        colors = listOf(colors.cottageGlow, colors.fish, colors.woodWarm)
    )
    val barBrush = Brush.verticalGradient(
        colors = listOf(colors.cottageGlow, colors.fish, colors.woodWarm)
    )

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier.graphicsLayer {
            rotationZ = rotationDegrees
            scaleX = scale
            scaleY = scale
        }
    ) {
        Box(
            modifier = Modifier
                .size(44.dp)
                .clip(CircleShape)
                .background(dialBrush)
                .border(BorderStroke(1.8.dp, bronzeRim), CircleShape)
        )
        Canvas(modifier = Modifier.size(34.dp)) {
            drawCircle(
                color = bronzeRim.copy(alpha = 0.40f),
                style = Stroke(
                    width = 1.5.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx()))
                )
            )
        }
        Box(
            modifier = Modifier
                .size(width = 46.dp, height = 11.dp)
                .shadow(2.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(CircleShape)
                .background(barBrush)
                .border(BorderStroke(1.6.dp, bronzeRim), CircleShape)
        )
        Box(
            modifier = Modifier
                .size(12.dp)
                .clip(CircleShape)
                .background(colors.cottageGlow)
                .border(BorderStroke(1.4.dp, bronzeRim), CircleShape)
        )
    }
}

@Composable
private fun GachaCapsuleDropOverlay(
    phase: CapsuleRevealPhase,
    splitProgress: Float
) {
    val colors = Palette.current
    val bronzeRim = Color(0xFF573D29)
    val topShape = remember { CapsuleHalfShape(isTop = true) }
    val bottomShape = remember { CapsuleHalfShape(isTop = false) }
    val sparkleShape = remember { CapsuleSparkleShape() }
    val dropY by animateFloatAsState(
        targetValue = if (phase == CapsuleRevealPhase.DROPPING) 92f else 12f,
        animationSpec = PeelMotion.bouncy(),
        label = "capsuleDropY"
    )
    val dropScale by animateFloatAsState(
        targetValue = if (phase == CapsuleRevealPhase.DROPPING) 0.85f else 1.18f,
        animationSpec = PeelMotion.bouncy(),
        label = "capsuleDropScale"
    )

    Box(contentAlignment = Alignment.Center) {
        if (phase == CapsuleRevealPhase.POPPING) {
            repeat(6) { idx ->
                val rad = idx * 60.0 * PI / 180.0
                val radiusDp = 26f + splitProgress * 38f
                val sx = (cos(rad) * radiusDp).toFloat()
                val sy = (sin(rad) * radiusDp).toFloat()
                val sparkleColor = if (idx % 2 == 0) colors.cottageGlow else colors.lavender

                Box(
                    modifier = Modifier
                        .offset(x = sx.dp, y = sy.dp)
                        .size(14.dp)
                        .graphicsLayer {
                            val sc = 0.6f + splitProgress * 0.6f
                            scaleX = sc
                            scaleY = sc
                            alpha = max(0f, 1f - splitProgress * 0.65f)
                        }
                        .clip(sparkleShape)
                        .background(sparkleColor)
                )
            }
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier
                .offset(y = dropY.dp)
                .graphicsLayer {
                    scaleX = dropScale
                    scaleY = dropScale
                }
        ) {
            Box(
                modifier = Modifier
                    .offset(x = (-splitProgress * 16f).dp, y = (-splitProgress * 24f).dp)
                    .graphicsLayer { rotationZ = -splitProgress * 28f }
                    .size(width = 48.dp, height = 26.dp)
                    .clip(topShape)
                    .background(colors.lavender)
                    .border(BorderStroke(1.8.dp, bronzeRim), topShape)
            )
            Box(
                modifier = Modifier
                    .offset(x = (splitProgress * 16f).dp, y = (splitProgress * 20f).dp)
                    .graphicsLayer { rotationZ = splitProgress * 24f }
                    .size(width = 48.dp, height = 26.dp)
                    .clip(bottomShape)
                    .background(colors.cottageGlow)
                    .border(BorderStroke(1.8.dp, bronzeRim), bottomShape)
            )
        }
    }
}

@Composable
internal fun GachaPrizeRevealDialog(
    result: GachaDrawResult,
    catalogItems: List<com.peelpage.penguinjournal.core.domain.items.ShopItem>,
    languageCode: String,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val creamText = Color(0xFFFCF7ED)
    val tapeStyle = if (result.isDuplicate) WashiTapeStyle.BUTTER else WashiTapeStyle.SAGE_GRID
    val categoryKind = remember(result.prize.id, catalogItems) {
        AssetCategoryKind.from(result.prize, catalogItems)
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
        ) {
            Box(modifier = Modifier.fillMaxWidth()) {
                DeckledPaperCard(
                    seed = 42,
                    contentPadding = PaddingValues(horizontal = 22.dp, vertical = 24.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(116.dp)
                                .clip(CircleShape)
                                .background(
                                    Brush.radialGradient(
                                        colors = listOf(
                                            colors.cottageGlow.copy(alpha = 0.72f),
                                            colors.butterSoft.copy(alpha = 0.35f),
                                            Color.Transparent
                                        )
                                    )
                                )
                        ) {
                            StickerArtwork(assetKey = result.prize.assetKey, size = 96.dp)
                        }

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            AssetCategoryBadge(
                                kind = categoryKind,
                                compact = false,
                                languageCode = languageCode
                            )
                            Text(
                                text = L10n.text(result.prize.rarity.titleKey, languageCode),
                                style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                                color = creamText,
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(raritySolidFill(result.prize.rarity, colors))
                                    .padding(horizontal = 10.dp, vertical = 4.dp)
                            )
                            if (!result.isDuplicate) {
                                Text(
                                    text = L10n.text("progress.gacha.new", languageCode),
                                    style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                                    color = creamText,
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(Color(0xFF4F6A51))
                                        .padding(horizontal = 10.dp, vertical = 4.dp)
                                )
                            }
                        }

                        Text(
                            text = L10n.text(gachaPrizeTitleKey(result.prize), languageCode),
                            style = PeelTypography.sectionTitle,
                            color = colors.ink,
                            textAlign = TextAlign.Center,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )

                        if (result.isDuplicate) {
                            Text(
                                text = L10n.format("progress.gacha.duplicate", languageCode, result.refundFish),
                                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                                color = colors.coral,
                                textAlign = TextAlign.Center
                            )
                        } else {
                            Text(
                                text = L10n.text("gachav2.unlockedInventory", languageCode),
                                style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
                                color = colors.waxSage,
                                textAlign = TextAlign.Center,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }

                        Spacer(modifier = Modifier.height(4.dp))

                        StitchedPillButton(
                            text = L10n.text("common.done", languageCode),
                            onClick = onDismiss,
                            role = StitchedPillRole.PRIMARY,
                            fullWidth = true
                        )
                    }
                }

                WashiTapeStrip(
                    style = tapeStyle,
                    width = 84.dp,
                    height = 20.dp,
                    rotationDegrees = -2f,
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .offset(y = (-9).dp)
                )
            }
        }
    }
}

@Composable
internal fun GachaPrizeRevealCard(
    result: GachaDrawResult,
    catalogItems: List<com.peelpage.penguinjournal.core.domain.items.ShopItem>,
    languageCode: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val tapeStyle = if (result.isDuplicate) WashiTapeStyle.BUTTER else WashiTapeStyle.SAGE_GRID
    val categoryKind = remember(result.prize.id, catalogItems) {
        AssetCategoryKind.from(result.prize, catalogItems)
    }

    Box(modifier = modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 42,
            contentPadding = PaddingValues(16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(72.dp)
                        .clip(CircleShape)
                        .background(colors.cottageGlow.copy(alpha = 0.55f))
                ) {
                    StickerArtwork(assetKey = result.prize.assetKey, size = 64.dp)
                }

                GachaPrizeRevealTextColumn(
                    result = result,
                    categoryKind = categoryKind,
                    languageCode = languageCode,
                    modifier = Modifier.weight(1f)
                )
            }
        }

        WashiTapeStrip(
            style = tapeStyle,
            width = 76.dp,
            height = 18.dp,
            rotationDegrees = -2f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun GachaPrizeRevealTextColumn(
    result: GachaDrawResult,
    categoryKind: AssetCategoryKind,
    languageCode: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val creamText = Color(0xFFFCF7ED)

    Column(
        verticalArrangement = Arrangement.spacedBy(5.dp),
        modifier = modifier
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            AssetCategoryBadge(
                kind = categoryKind,
                compact = true,
                languageCode = languageCode
            )
            Text(
                text = L10n.text(result.prize.rarity.titleKey, languageCode),
                style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.Bold),
                color = creamText,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(raritySolidFill(result.prize.rarity, colors))
                    .padding(horizontal = 8.dp, vertical = 3.dp)
            )
            if (!result.isDuplicate) {
                Text(
                    text = L10n.text("progress.gacha.new", languageCode),
                    style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.Bold),
                    color = creamText,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(Color(0xFF4F6A51))
                        .padding(horizontal = 8.dp, vertical = 3.dp)
                )
            }
        }

        Text(
            text = L10n.text(gachaPrizeTitleKey(result.prize), languageCode),
            style = PeelTypography.cardTitle,
            color = colors.ink,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )

        if (result.isDuplicate) {
            Text(
                text = L10n.format("progress.gacha.duplicate", languageCode, result.refundFish),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                color = colors.coral
            )
        } else {
            Text(
                text = L10n.text("gachav2.unlockedInventory", languageCode),
                style = PeelTypography.caption(),
                color = colors.waxSage,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

private suspend fun PointerInputScope.detectClockwiseCrankDrag(
    minRadiusPx: Float,
    onCrankDragDelta: (Float) -> Unit,
    onCrankDragEnd: () -> Unit
) {
    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false)
        val cx = size.width * 0.5f
        val cy = size.height * 0.5f
        var lastAngleDeg: Float? = null

        while (true) {
            val event = awaitPointerEvent()
            val change = event.changes.firstOrNull { it.id == down.id } ?: break
            if (!change.pressed) {
                change.consume()
                break
            }
            val dx = change.position.x - cx
            val dy = change.position.y - cy
            if (hypot(dx, dy) > minRadiusPx) {
                change.consume()
                val curDeg = (atan2(dy, dx) * 180.0 / PI).toFloat()
                val prev = lastAngleDeg
                if (prev != null) {
                    val delta = normalizeAngleDelta(curDeg - prev)
                    if (delta > 0f) onCrankDragDelta(delta)
                }
                lastAngleDeg = curDeg
            }
        }
        onCrankDragEnd()
    }
}

private fun normalizeAngleDelta(rawDelta: Float): Float = when {
    rawDelta < -180f -> rawDelta + 360f
    rawDelta > 180f -> rawDelta - 360f
    else -> rawDelta
}

@Composable
private fun GachaPrizePoolGrid(
    pool: List<GachaPoolEntry>,
    catalogItems: List<com.peelpage.penguinjournal.core.domain.items.ShopItem>,
    gachaOwnedIds: Set<String>,
    ownedItemQuantities: Map<String, Int>,
    languageCode: String
) {
    val colors = Palette.current
    val rows = remember(pool) { pool.chunked(2) }

    Column(
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(
            text = L10n.text("progress.gacha.poolTitle", languageCode),
            style = PeelTypography.sectionTitle,
            color = colors.ink
        )

        rows.forEach { rowEntries ->
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                val first = rowEntries[0]
                val firstOwned = gachaOwnedIds.contains(first.canonicalId) ||
                    (ownedItemQuantities[first.canonicalId] ?: 0) > 0
                GachaPoolEntryCard(
                    entry = first,
                    categoryKind = AssetCategoryKind.from(first, catalogItems),
                    owned = firstOwned,
                    languageCode = languageCode,
                    modifier = Modifier.weight(1f)
                )

                if (rowEntries.size > 1) {
                    val second = rowEntries[1]
                    val secondOwned = gachaOwnedIds.contains(second.canonicalId) ||
                        (ownedItemQuantities[second.canonicalId] ?: 0) > 0
                    GachaPoolEntryCard(
                        entry = second,
                        categoryKind = AssetCategoryKind.from(second, catalogItems),
                        owned = secondOwned,
                        languageCode = languageCode,
                        modifier = Modifier.weight(1f)
                    )
                } else {
                    Spacer(modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun GachaPoolEntryCard(
    entry: GachaPoolEntry,
    categoryKind: AssetCategoryKind,
    owned: Boolean,
    languageCode: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val cardShape = RoundedCornerShape(16.dp)
    val creamText = Color(0xFFFCF7ED)

    Box(
        modifier = modifier
            .shadow(3.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(cardShape)
            .background(colors.paperCream)
            .drawBehind {
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.65f),
                    cornerRadius = CornerRadius(16.dp.toPx(), 16.dp.toPx()),
                    style = Stroke(
                        width = 1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            .padding(11.dp)
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                AssetCategoryBadge(
                    kind = categoryKind,
                    compact = true,
                    languageCode = languageCode
                )
                Spacer(modifier = Modifier.weight(1f))
                if (owned) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(Color(0xFF4F6A51))
                            .padding(horizontal = 7.dp, vertical = 3.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Default.Check,
                            contentDescription = null,
                            tint = creamText,
                            modifier = Modifier.size(9.dp)
                        )
                        Text(
                            text = L10n.text("editor.owned", languageCode),
                            style = PeelTypography.body(sizeSp = 10f, weight = FontWeight.Bold),
                            color = creamText,
                            maxLines = 1
                        )
                    }
                }
            }

            StickerArtwork(
                assetKey = entry.assetKey,
                size = 64.dp,
                modifier = Modifier.padding(top = 2.dp)
            )

            Text(
                text = L10n.text(gachaPrizeTitleKey(entry), languageCode),
                style = PeelTypography.handwritten(16.5f),
                color = colors.ink,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )

            Text(
                text = L10n.text(entry.rarity.titleKey, languageCode),
                style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.SemiBold),
                color = rarityTextColor(entry.rarity, colors),
                maxLines = 1,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(rarityTint(entry.rarity, colors))
                    .border(BorderStroke(0.9.dp, rarityBorderColor(entry.rarity, colors)), CircleShape)
                    .padding(horizontal = 9.dp, vertical = 3.dp)
            )
        }
    }
}

private fun raritySolidFill(rarity: GachaRarity, colors: PeelColors): Color = when (rarity) {
    GachaRarity.COMMON -> Color(0xFF70543B)
    GachaRarity.RARE -> colors.lavender
    GachaRarity.EPIC -> colors.coral
}

private fun rarityTextColor(rarity: GachaRarity, colors: PeelColors): Color = when (rarity) {
    GachaRarity.COMMON -> if (colors.isDark) Color(0xFFF0E0C9) else Color(0xFF57402E)
    GachaRarity.RARE -> if (colors.isDark) Color(0xFFE0D6FA) else colors.lavender
    GachaRarity.EPIC -> if (colors.isDark) Color(0xFFFFD1C2) else colors.coral
}

private fun rarityTint(rarity: GachaRarity, colors: PeelColors): Color = when (rarity) {
    GachaRarity.COMMON -> if (colors.isDark) Color(0xFF4A4036) else colors.butterSoft.copy(alpha = 0.85f)
    GachaRarity.RARE -> colors.lavenderSoft
    GachaRarity.EPIC -> if (colors.isDark) colors.coral.copy(alpha = 0.24f) else colors.butterSoft
}

private fun rarityBorderColor(rarity: GachaRarity, colors: PeelColors): Color = when (rarity) {
    GachaRarity.COMMON -> if (colors.isDark) Color(0xFFA88F70).copy(alpha = 0.78f) else Color(0xFF735940).copy(alpha = 0.38f)
    GachaRarity.RARE -> colors.lavender.copy(alpha = 0.55f)
    GachaRarity.EPIC -> colors.coral.copy(alpha = 0.55f)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun GachaOddsModalSheet(
    languageCode: String,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val pool = GachaEngine.defaultPool
    val totalWeight = max(1, pool.sumOf { max(1, it.weight) })
    val tiers = listOf(GachaRarity.COMMON, GachaRarity.RARE, GachaRarity.EPIC)

    fun pct(weight: Int): String =
        String.format(Locale.US, "%.2f%%", weight.toDouble() * 100.0 / totalWeight.toDouble())

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
        ) {
            MarketSheetTopBar(
                title = L10n.text("gacha.odds.title", languageCode),
                closeLabel = L10n.text("common.close", languageCode),
                onClose = onDismiss
            )

            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 18.dp, vertical = 12.dp)
            ) {
                DeckledPaperCard(
                    containerColor = colors.paperCream,
                    seed = 83,
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(
                            text = L10n.text("gacha.odds.summary", languageCode),
                            style = PeelTypography.cardTitle,
                            color = colors.ink
                        )
                        tiers.forEach { tier ->
                            val subset = pool.filter { it.rarity == tier }
                            val tierWeight = subset.sumOf { max(1, it.weight) }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Text(
                                    text = "${L10n.text(tier.titleKey, languageCode)} (${subset.size})",
                                    style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.SemiBold),
                                    color = colors.ink
                                )
                                Text(
                                    text = pct(tierWeight),
                                    style = PeelTypography.fishDigits.copy(fontSize = 14.5.sp, fontWeight = FontWeight.Bold),
                                    color = colors.lavender
                                )
                            }
                        }
                    }
                }

                DeckledPaperCard(
                    containerColor = colors.butterSoft,
                    seed = 84,
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        text = L10n.text("gacha.odds.pity", languageCode),
                        style = PeelTypography.body(sizeSp = 13.5f),
                        color = colors.ink
                    )
                }

                DeckledPaperCard(
                    containerColor = colors.paperCream,
                    seed = 85,
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = L10n.text("gacha.odds.items", languageCode),
                            style = PeelTypography.cardTitle,
                            color = colors.ink
                        )
                        pool.forEach { entry ->
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Text(
                                    text = L10n.text(gachaPrizeTitleKey(entry), languageCode),
                                    style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Medium),
                                    color = colors.ink,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                Text(
                                    text = L10n.text(entry.rarity.titleKey, languageCode),
                                    style = PeelTypography.caption(),
                                    color = colors.inkSecondary
                                )
                                Text(
                                    text = pct(entry.weight),
                                    style = PeelTypography.fishDigits.copy(fontSize = 13.sp, fontWeight = FontWeight.SemiBold),
                                    color = colors.inkSecondary
                                )
                            }
                        }
                    }
                }

                Spacer(modifier = Modifier.height(16.dp))
            }
        }
    }
}
