package com.peelpage.penguinjournal.feature.penguin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.supabase.AnnouncementLetter
import com.peelpage.penguinjournal.core.data.supabase.FriendRecord
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryBadge
import com.peelpage.penguinjournal.core.designsystem.component.AssetCategoryKind
import com.peelpage.penguinjournal.core.designsystem.component.CompactRewardChip
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperShape
import com.peelpage.penguinjournal.core.designsystem.component.EmptyStage
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBar
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBarStyle
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentItem
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigView
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAdventureState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonClipEvaluator
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.AntarcticaLandmark
import com.peelpage.penguinjournal.core.domain.world.SeasonalEvent
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventEngine
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventProgress
import com.peelpage.penguinjournal.core.domain.world.SeasonalEventTier
import com.peelpage.penguinjournal.core.platform.notification.ReminderScheduler
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private data class VoyageSegment(
    val from: String,
    val to: String,
    val bendDp: Float
)

private val antarcticVoyageSegments = listOf(
    VoyageSegment("glacier_post", "cocoa_cabin", -14f),
    VoyageSegment("glacier_post", "aurora_station", -18f),
    VoyageSegment("cocoa_cabin", "whale_bay", -12f),
    VoyageSegment("whale_bay", "shipwreck_museum", 14f),
    VoyageSegment("cocoa_cabin", "iceberg_cafe", -10f),
    VoyageSegment("iceberg_cafe", "aurora_station", -12f),
    VoyageSegment("iceberg_cafe", "penguin_springs", 12f),
    VoyageSegment("shipwreck_museum", "starlight_cape", 14f),
    VoyageSegment("starlight_cape", "penguin_springs", 12f)
)

@Composable
internal fun WorldMapSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()

    var selectedLandmark by remember {
        val activeDest = appState.penguinState.adventure?.takeIf { !it.claimed }?.destinationID
        val initial = activeDest?.let { AdventureCatalog.landmark(it) } ?: AdventureCatalog.landmarks.first()
        mutableStateOf(initial)
    }
    var claimedPostcard by remember { mutableStateOf<AntarcticaLandmark?>(null) }
    var claimedFish by remember { mutableIntStateOf(0) }
    var claiming by remember { mutableStateOf(false) }
    var countdownTick by remember { mutableIntStateOf(0) }

    val activeAdventure = appState.penguinState.adventure?.takeIf { !it.claimed }

    LaunchedEffect(activeAdventure) {
        if (activeAdventure == null) return@LaunchedEffect
        while (isActive) {
            delay(1000L)
            countdownTick += 1
        }
    }

    val nowMillis = remember(countdownTick, activeAdventure) { System.currentTimeMillis() }
    val postcards = appState.penguinState.postcards
    val collectedCount = remember(postcards) { AdventureEngine.collectedLandmarkCount(postcards) }

    fun handleClaimAdventure() {
        if (claiming) return
        claiming = true
        ReminderScheduler.cancelAdventureReturn(context)
        scope.launch {
            val result = appStore.claimAdventure()
            claiming = false
            if (result != null) {
                val (destId, fish) = result
                SoundPlayer.play(EditorSFX.FISH_CHIME)
                PeelHaptics.celebrate(context)
                claimedFish = fish
                claimedPostcard = AdventureCatalog.landmark(destId)
            }
        }
    }

    fun handleDepartSelected() {
        PeelHaptics.solid(context, 0.75f)
        scope.launch {
            val started = appStore.startAdventure(selectedLandmark.id)
            if (started != null && appState.remindersEnabled && appState.adventureReminderEnabled) {
                ReminderScheduler.scheduleAdventureReturn(
                    context = context,
                    returnsAtMillis = started.returnsAtEpochMillis,
                    languageCode = lang,
                    penguinName = appState.penguinDisplayName,
                    quietMode = appState.penguinState.quietMode
                )
            }
        }
    }

    PenguinModalSheet(
        title = L10n.text("world.map.title", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp)
        ) {
            WorldMapHeaderStats(
                collectedCount = collectedCount,
                isPro = appState.isPro,
                lang = lang
            )

            if (activeAdventure != null) {
                ActiveAdventureBanner(
                    adventure = activeAdventure,
                    nowMillis = nowMillis,
                    claiming = claiming,
                    lang = lang,
                    onClaim = ::handleClaimAdventure
                )
            }

            AntarcticParchmentMapCanvas(
                selectedLandmark = selectedLandmark,
                activeDestinationId = activeAdventure?.destinationID,
                postcards = postcards,
                lang = lang,
                onSelectLandmark = { landmark ->
                    PeelHaptics.selection(context)
                    selectedLandmark = landmark
                }
            )

            LandmarkDetailCard(
                landmark = selectedLandmark,
                postcards = postcards,
                isPro = appState.isPro,
                hasActiveAdventure = activeAdventure != null,
                lang = lang,
                onDepart = ::handleDepartSelected,
                onUseInJournal = {
                    PeelHaptics.soft(context)
                    onDismiss()
                    callbacks.onOpenTodayCompose(null, selectedLandmark.postcardAssetKey)
                }
            )

            Spacer(modifier = Modifier.height(10.dp))
        }
    }

    val rewardLandmark = claimedPostcard
    if (rewardLandmark != null) {
        PostcardRewardDialog(
            landmark = rewardLandmark,
            claimedFish = claimedFish,
            lang = lang,
            onUseInJournal = {
                PeelHaptics.soft(context)
                claimedPostcard = null
                onDismiss()
                callbacks.onOpenTodayCompose(null, rewardLandmark.postcardAssetKey)
            },
            onClose = {
                PeelHaptics.soft(context, 0.5f)
                claimedPostcard = null
            }
        )
    }
}

@Composable
private fun WorldMapHeaderStats(
    collectedCount: Int,
    isPro: Boolean,
    lang: String
) {
    val colors = Palette.current
    val total = max(1, AdventureCatalog.landmarks.size)
    val ratio = (collectedCount.toDouble() / total.toDouble()).coerceIn(0.0, 1.0)

    DeckledPaperCard(
        seed = 13,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(16.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = L10n.format("world.map.progress", lang, collectedCount),
                    style = PeelTypography.cardTitle,
                    color = colors.ink,
                    maxLines = 1
                )
                if (isPro) {
                    Text(
                        text = L10n.text("world.map.proHalf", lang),
                        style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                        color = colors.lavender,
                        maxLines = 1
                    )
                }
            }
            MiniStationeryProgressBar(
                fraction = ratio,
                tint = colors.waxSage,
                height = 10.dp,
                modifier = Modifier.width(96.dp)
            )
        }
    }
}

@Composable
private fun ActiveAdventureBanner(
    adventure: PenguinAdventureState,
    nowMillis: Long,
    claiming: Boolean,
    lang: String,
    onClaim: () -> Unit
) {
    val colors = Palette.current
    val landmark = AdventureCatalog.landmark(adventure.destinationID)
    val ready = AdventureEngine.isReadyToClaim(adventure, nowMillis)
    val progress = AdventureEngine.progress(adventure, nowMillis)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 23,
            containerColor = colors.butterSoft.copy(alpha = 0.76f),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        text = L10n.text(if (ready) "world.map.ready" else "world.map.activeTitle", lang),
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        modifier = Modifier.weight(1f)
                    )
                    if (!ready) {
                        val remaining = AdventureEngine.remainingSeconds(adventure, nowMillis)
                        Text(
                            text = formatRemainingMinutes(remaining),
                            style = PeelTypography.caption(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary
                        )
                    }
                }
                if (landmark != null) {
                    Text(
                        text = L10n.text(landmark.titleKey, lang),
                        style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.Medium),
                        color = colors.inkSecondary
                    )
                }
                MiniStationeryProgressBar(
                    fraction = progress,
                    tint = if (ready) colors.waxSage else colors.lavender,
                    height = 9.dp
                )
                if (ready) {
                    StitchedPillButton(
                        text = L10n.text("world.map.claim", lang),
                        onClick = onClaim,
                        role = StitchedPillRole.PRIMARY,
                        fullWidth = true,
                        enabled = !claiming,
                        trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key
                    )
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.CORAL,
            width = 88.dp,
            height = 18.dp,
            rotationDegrees = -1.5f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-7).dp)
        )
    }
}

@Composable
private fun AntarcticParchmentMapCanvas(
    selectedLandmark: AntarcticaLandmark,
    activeDestinationId: String?,
    postcards: List<String>,
    lang: String,
    onSelectLandmark: (AntarcticaLandmark) -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val chartShape = remember { DeckledPaperShape(seed = 37, amplitudeDp = 2.0f, segmentDp = 14f) }
    val parchmentBmp = remember(context) { AssetBitmapCache.load(context, "map_parchment_bg") }
    val hasParchment = parchmentBmp != null
    val darkFilter = remember(colors.isDark) {
        if (colors.isDark) ColorFilter.tint(Color(0xFFD6C9BD), BlendMode.Modulate) else null
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp)
    ) {
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .height(286.dp)
                .shadow(8.dp, chartShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(chartShape)
                .background(colors.glacierSoft)
                .border(1.1.dp, colors.stitchLine.copy(alpha = 0.65f), chartShape)
        ) {
            val mapW = maxWidth
            val mapH = maxHeight

            if (parchmentBmp != null) {
                Image(
                    bitmap = parchmentBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    colorFilter = darkFilter,
                    modifier = Modifier.fillMaxSize()
                )
            }
            PaperGrainOverlay(opacity = 0.045f, seed = 0x43485254L, modifier = Modifier.matchParentSize())

            VoyageRoutesCanvas(
                selectedLandmarkId = selectedLandmark.id,
                activeDestinationId = activeDestinationId,
                hasParchment = hasParchment
            )

            StickerArtwork(
                assetKey = "stk_deco_compass",
                size = 48.dp,
                modifier = Modifier
                    .offset(x = mapW * 0.89f - 24.dp, y = mapH * 0.84f - 24.dp)
                    .graphicsLayer {
                        rotationZ = -8f
                        alpha = 0.92f
                    }
            )

            for (landmark in AdventureCatalog.landmarks) {
                val isSelected = selectedLandmark.id == landmark.id
                val visited = AdventureEngine.visitCount(landmark.id, postcards) > 0
                val isCurrentVoyage = activeDestinationId == landmark.id
                val pinBoxSize = 56.dp
                LandmarkPinNode(
                    landmark = landmark,
                    isSelected = isSelected,
                    visited = visited,
                    isCurrentVoyage = isCurrentVoyage,
                    hasParchment = hasParchment,
                    title = L10n.text(landmark.titleKey, lang),
                    onClick = { onSelectLandmark(landmark) },
                    modifier = Modifier.offset(
                        x = mapW * landmark.mapX.toFloat() - pinBoxSize * 0.5f,
                        y = mapH * landmark.mapY.toFloat() - pinBoxSize * 0.5f
                    )
                )
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.BUTTER,
            width = 62.dp,
            height = 16.dp,
            rotationDegrees = -14f,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = (-6).dp, y = (-4).dp)
        )
        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 62.dp,
            height = 16.dp,
            rotationDegrees = 14f,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 6.dp, y = (-4).dp)
        )
    }
}

@Composable
private fun VoyageRoutesCanvas(
    selectedLandmarkId: String,
    activeDestinationId: String?,
    hasParchment: Boolean
) {
    val colors = Palette.current
    Canvas(modifier = Modifier.fillMaxSize()) {
        val defaultColor = if (hasParchment) {
            Color(0xFF473324).copy(alpha = if (colors.isDark) 0.78f else 0.58f)
        } else {
            colors.inkSecondary.copy(alpha = 0.65f)
        }
        val highlightColor = if (hasParchment) Color(0xFFD65945) else colors.coral
        val dash = PathEffect.dashPathEffect(floatArrayOf(5.5.dp.toPx(), 4.5.dp.toPx()))

        for (seg in antarcticVoyageSegments) {
            val a = AdventureCatalog.landmark(seg.from) ?: continue
            val b = AdventureCatalog.landmark(seg.to) ?: continue
            val p0 = Offset(size.width * a.mapX.toFloat(), size.height * a.mapY.toFloat())
            val p1 = Offset(size.width * b.mapX.toFloat(), size.height * b.mapY.toFloat())
            val midX = (p0.x + p1.x) * 0.5f
            val midY = (p0.y + p1.y) * 0.5f
            val dx = p1.x - p0.x
            val dy = p1.y - p0.y
            val len = max(1f, hypot(dx, dy))
            val bendPx = seg.bendDp.dp.toPx()
            val ctrlX = midX + (-dy / len) * bendPx
            val ctrlY = midY + (dx / len) * bendPx

            val path = Path().apply {
                moveTo(p0.x, p0.y)
                quadraticTo(ctrlX, ctrlY, p1.x, p1.y)
            }
            val highlighted = isSegmentHighlighted(seg, selectedLandmarkId, activeDestinationId)
            drawPath(
                path = path,
                color = if (highlighted) highlightColor else defaultColor,
                style = Stroke(
                    width = (if (highlighted) 2.3.dp else 1.65.dp).toPx(),
                    cap = StrokeCap.Round,
                    pathEffect = dash
                )
            )
        }
    }
}

private fun isSegmentHighlighted(
    seg: VoyageSegment,
    selectedId: String,
    activeId: String?
): Boolean {
    if (selectedId == seg.from || selectedId == seg.to) return true
    return activeId != null && (activeId == seg.from || activeId == seg.to)
}

@Composable
private fun LandmarkPinNode(
    landmark: AntarcticaLandmark,
    isSelected: Boolean,
    visited: Boolean,
    isCurrentVoyage: Boolean,
    hasParchment: Boolean,
    title: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val iconSize = if (isSelected) 52.dp else 44.dp
    val ringColor = if (hasParchment) Color(0xFFD65945) else colors.coral
    val haloFill = if (hasParchment) Color(0xFFFCF5E6).copy(alpha = 0.92f) else colors.paperCream.copy(alpha = 0.90f)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(56.dp)
            .semantics {
                role = Role.Button
                contentDescription = title
            }
            .clickable(onClick = onClick)
    ) {
        if (isSelected || isCurrentVoyage) {
            Box(
                modifier = Modifier
                    .size(iconSize + 8.dp)
                    .shadow(4.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                    .clip(CircleShape)
                    .background(haloFill)
                    .drawBehind {
                        if (isSelected) {
                            drawCircle(
                                color = ringColor,
                                radius = size.minDimension * 0.5f - 1.2.dp.toPx(),
                                style = Stroke(
                                    width = 2.1.dp.toPx(),
                                    cap = StrokeCap.Round,
                                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.5.dp.toPx(), 3.dp.toPx()))
                                )
                            )
                        }
                    }
            )
        }
        StickerArtwork(assetKey = landmark.mapAssetKey, size = iconSize)
        if (visited) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .offset(x = (-2).dp, y = (-2).dp)
                    .size(11.dp)
                    .clip(CircleShape)
                    .background(colors.waxSage)
                    .border(1.5.dp, colors.stickerWhite, CircleShape)
            )
        }
    }
}

@Composable
private fun LandmarkDetailCard(
    landmark: AntarcticaLandmark,
    postcards: List<String>,
    isPro: Boolean,
    hasActiveAdventure: Boolean,
    lang: String,
    onDepart: () -> Unit,
    onUseInJournal: () -> Unit
) {
    val colors = Palette.current
    val visits = AdventureEngine.visitCount(landmark.id, postcards)
    val durationSec = AdventureEngine.effectiveDurationSeconds(landmark, isPro)
    val visitRatio = min(1.0, min(visits, landmark.requiredVisits).toDouble() / max(1, landmark.requiredVisits).toDouble())

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 2.dp)
    ) {
        DeckledPaperCard(
            seed = 53,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    StickerArtwork(assetKey = landmark.postcardAssetKey, size = 68.dp)
                    Column(
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        AssetCategoryBadge(
                            kind = AssetCategoryKind.POSTCARD,
                            compact = true,
                            languageCode = lang
                        )
                        Text(
                            text = L10n.text(landmark.titleKey, lang),
                            style = PeelTypography.sectionTitle,
                            color = colors.ink,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                        val metaLine = "${L10n.format("world.map.visits", lang, visits)} · " +
                            formatDurationHours(durationSec)
                        Text(
                            text = metaLine,
                            style = PeelTypography.caption(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                MiniStationeryProgressBar(
                    fraction = visitRatio,
                    tint = if (visits > 0) colors.waxSage else colors.lavender,
                    height = 8.dp
                )

                Row(
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    StitchedPillButton(
                        text = L10n.text("world.map.depart", lang),
                        onClick = onDepart,
                        role = if (hasActiveAdventure) StitchedPillRole.CREAM else StitchedPillRole.PRIMARY,
                        compact = true,
                        enabled = !hasActiveAdventure
                    )
                    if (visits > 0) {
                        StitchedPillButton(
                            text = L10n.text("world.map.useInJournal", lang),
                            onClick = onUseInJournal,
                            role = StitchedPillRole.CREAM,
                            compact = true
                        )
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.LAVENDER,
            width = 88.dp,
            height = 18.dp,
            rotationDegrees = 1.2f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-7).dp)
        )
    }
}

@Composable
private fun PostcardRewardDialog(
    landmark: AntarcticaLandmark,
    claimedFish: Int,
    lang: String,
    onUseInJournal: () -> Unit,
    onClose: () -> Unit
) {
    Dialog(onDismissRequest = onClose) {
        PostcardRewardCardBody(
            landmark = landmark,
            claimedFish = claimedFish,
            lang = lang,
            onUseInJournal = onUseInJournal,
            onClose = onClose
        )
    }
}

@Composable
private fun PostcardRewardCardBody(
    landmark: AntarcticaLandmark,
    claimedFish: Int,
    lang: String,
    onUseInJournal: () -> Unit,
    onClose: () -> Unit
) {
    val colors = Palette.current
    Box(modifier = Modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 71,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(horizontal = 22.dp, vertical = 24.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                AssetCategoryBadge(
                    kind = AssetCategoryKind.POSTCARD,
                    compact = false,
                    languageCode = lang
                )
                StickerArtwork(assetKey = landmark.postcardAssetKey, size = 156.dp)
                Text(
                    text = L10n.text(landmark.titleKey, lang),
                    style = PeelTypography.pageTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center
                )
                if (claimedFish > 0) {
                    FishChip(amount = claimedFish, onClick = {})
                }
                StitchedPillButton(
                    text = L10n.text("world.map.useInJournal", lang),
                    onClick = onUseInJournal,
                    role = StitchedPillRole.PRIMARY,
                    fullWidth = true
                )
                StitchedPillButton(
                    text = L10n.text("common.close", lang),
                    onClick = onClose,
                    role = StitchedPillRole.CREAM,
                    fullWidth = true
                )
            }
        }
        WashiTapeStrip(
            style = WashiTapeStyle.CORAL,
            width = 96.dp,
            height = 20.dp,
            rotationDegrees = -1.8f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

private fun formatDurationHours(seconds: Double): String {
    val hours = seconds / 3600.0
    val roundedInt = hours.roundToInt()
    return if (abs(hours - roundedInt.toDouble()) < 0.01) {
        "${roundedInt}h"
    } else {
        String.format(Locale.US, "%.1fh", hours)
    }
}

private fun formatRemainingMinutes(seconds: Double): String {
    val mins = max(0, ceil(seconds / 60.0).toInt())
    val h = mins / 60
    val m = mins % 60
    return if (h > 0) "${h}h ${m}m" else "${m}m"
}

private enum class SeasonalTrackTab {
    FREE,
    PRO
}

@Composable
internal fun SeasonalEventSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()

    var selectedTrack by remember { mutableStateOf(SeasonalTrackTab.FREE) }
    var busyTierKey by remember { mutableStateOf<String?>(null) }
    val nowMillis = remember { System.currentTimeMillis() }
    val event = appState.seasonalEvent
    val progress = appState.seasonalProgress
    val isActive = event.isActive(nowMillis)

    val trackSegments = remember(lang) {
        listOf(
            WashiSegmentItem(SeasonalTrackTab.FREE, L10n.text("world.event.freeTrack", lang), WashiTapeStyle.SAGE_GRID),
            WashiSegmentItem(SeasonalTrackTab.PRO, L10n.text("world.event.proTrack", lang), WashiTapeStyle.LAVENDER)
        )
    }

    fun handleClaimEventTier(tier: SeasonalEventTier, isProTrack: Boolean) {
        if (busyTierKey != null) return
        busyTierKey = "${event.id}:$isProTrack:${tier.tier}"
        val itemId = if (isProTrack) tier.proRewardItemID else tier.freeRewardItemID
        val rewardItem = itemId?.let { id -> appState.shopItems.firstOrNull { it.id == id } }
        scope.launch {
            val earned = appStore.claimSeasonalEventTier(tier.tier, proTrack = isProTrack)
            busyTierKey = null
            SoundPlayer.play(EditorSFX.FISH_CHIME)
            PeelHaptics.celebrate(context)
            if (rewardItem != null) {
                callbacks.onShowToast(rewardItem.title(lang), rewardItem.assetKey, null, null)
            } else if (earned > 0) {
                callbacks.onShowToast(
                    L10n.format("fish.shortfall.claimedToast", lang, earned),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            }
        }
    }

    PenguinModalSheet(
        title = L10n.text("world.event.title", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp)
        ) {
            if (!isActive) {
                DeckledPaperCard(
                    seed = 19,
                    containerColor = colors.paperCream,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    EmptyStage(
                        stickerKey = UIStickerAsset.EMPTY_SHOP.key,
                        title = L10n.text("world.event.empty", lang)
                    )
                }
            } else {
                SeasonalEventHeaderCard(
                    event = event,
                    progress = progress,
                    fishBalance = appState.fishBalance,
                    nowMillis = nowMillis,
                    lang = lang,
                    onOpenLedger = callbacks.onOpenLedger
                )

                WashiSegmentBar(
                    selection = selectedTrack,
                    items = trackSegments,
                    onSelect = { selectedTrack = it },
                    style = WashiSegmentBarStyle.WASHI_TAPE
                )

                SeasonalEventTierList(
                    tiers = event.tiers,
                    progress = progress,
                    isProTrack = selectedTrack == SeasonalTrackTab.PRO,
                    isUserPro = appState.isPro,
                    appState = appState,
                    busy = busyTierKey != null,
                    lang = lang,
                    onOpenPaywall = {
                        PeelHaptics.soft(context)
                        callbacks.onOpenPaywall()
                    },
                    onClaimTier = ::handleClaimEventTier
                )
            }
            Spacer(modifier = Modifier.height(10.dp))
        }
    }
}

@Composable
private fun SeasonalEventTierList(
    tiers: List<SeasonalEventTier>,
    progress: SeasonalEventProgress,
    isProTrack: Boolean,
    isUserPro: Boolean,
    appState: PeelAppState,
    busy: Boolean,
    lang: String,
    onOpenPaywall: () -> Unit,
    onClaimTier: (SeasonalEventTier, Boolean) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        for (tier in tiers) {
            SeasonalEventTierCard(
                tier = tier,
                progress = progress,
                isProTrack = isProTrack,
                isUserPro = isUserPro,
                appState = appState,
                busy = busy,
                lang = lang,
                onOpenPaywall = onOpenPaywall,
                onClaimTier = { pro -> onClaimTier(tier, pro) }
            )
        }
    }
}

@Composable
private fun SeasonalEventHeaderCard(
    event: SeasonalEvent,
    progress: SeasonalEventProgress,
    fishBalance: Int,
    nowMillis: Long,
    lang: String,
    onOpenLedger: () -> Unit
) {
    val colors = Palette.current
    val maxPoints = max(1, event.tiers.lastOrNull()?.pointsRequired ?: 280)
    val ratio = (progress.points.toDouble() / maxPoints.toDouble()).coerceIn(0.0, 1.0)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 19,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 22.dp, bottom = 18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                SeasonalEventHeaderSummaryRow(
                    event = event,
                    points = progress.points,
                    fishBalance = fishBalance,
                    nowMillis = nowMillis,
                    lang = lang,
                    onOpenLedger = onOpenLedger
                )

                MiniStationeryProgressBar(
                    fraction = ratio,
                    tint = colors.lavender,
                    height = 9.dp
                )

                Text(
                    text = L10n.text("world.event.hint", lang),
                    style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Medium),
                    color = colors.inkTertiary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.CORAL,
            width = 96.dp,
            height = 20.dp,
            rotationDegrees = -1.4f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-8).dp)
        )
    }
}

@Composable
private fun SeasonalEventHeaderSummaryRow(
    event: SeasonalEvent,
    points: Int,
    fishBalance: Int,
    nowMillis: Long,
    lang: String,
    onOpenLedger: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        StickerArtwork(assetKey = event.badgeAssetKey, size = 58.dp)
        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = event.title(lang),
                style = PeelTypography.sectionTitle,
                color = colors.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = L10n.format("world.event.daysLeft", lang, event.daysRemaining(nowMillis)),
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary
                )
                Text(
                    text = "·",
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary
                )
                Text(
                    text = L10n.format("world.event.points", lang, points),
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                    color = colors.lavender
                )
            }
        }
        FishChip(amount = fishBalance, onClick = onOpenLedger)
    }
}

@Composable
private fun SeasonalEventTierCard(
    tier: SeasonalEventTier,
    progress: SeasonalEventProgress,
    isProTrack: Boolean,
    isUserPro: Boolean,
    appState: PeelAppState,
    busy: Boolean,
    lang: String,
    onOpenPaywall: () -> Unit,
    onClaimTier: (isProTrack: Boolean) -> Unit
) {
    val colors = Palette.current
    val unlocked = progress.points >= tier.pointsRequired
    val claimed = if (isProTrack) {
        progress.claimedProTiers.contains(tier.tier)
    } else {
        progress.claimedFreeTiers.contains(tier.tier)
    }
    val fish = if (isProTrack) tier.proRewardFish else tier.freeRewardFish
    val itemId = if (isProTrack) tier.proRewardItemID else tier.freeRewardItemID
    val rewardItem = remember(appState.shopItems, itemId) {
        itemId?.let { id -> appState.shopItems.firstOrNull { it.id == id } }
    }
    val canClaim = if (isProTrack) {
        SeasonalEventEngine.canClaimPro(tier, progress, isUserPro)
    } else {
        SeasonalEventEngine.canClaimFree(tier, progress)
    }
    val lockedByPro = isProTrack && !isUserPro

    val cardFill = when {
        claimed -> colors.sageSoft.copy(alpha = 0.6f)
        isProTrack -> colors.lavenderSoft.copy(alpha = 0.42f)
        else -> colors.paperCream
    }

    DeckledPaperCard(
        seed = tier.tier * 17 + 7,
        containerColor = cardFill,
        contentPadding = PaddingValues(16.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(48.dp)
                    .clip(CircleShape)
                    .background(if (unlocked) colors.butterSoft else colors.canvas)
                    .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), CircleShape)
            ) {
                when {
                    rewardItem != null -> StickerArtwork(assetKey = rewardItem.assetKey, size = 36.dp)
                    isProTrack -> StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 30.dp)
                    else -> StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 30.dp)
                }
            }

            Column(
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.weight(1f)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = L10n.format("world.event.tier", lang, tier.tier),
                        style = PeelTypography.cardTitle,
                        color = colors.ink
                    )
                    Text(text = "·", color = colors.inkTertiary)
                    Text(
                        text = L10n.format("world.event.points", lang, tier.pointsRequired),
                        style = PeelTypography.caption(sizeSp = 13f, weight = FontWeight.SemiBold),
                        color = if (unlocked) colors.waxSage else colors.inkTertiary
                    )
                }
                if (fish > 0) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 15.dp)
                        Text(
                            text = L10n.format("world.event.fishReward", lang, fish),
                            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                            color = colors.ink
                        )
                    }
                }
                if (rewardItem != null) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        AssetCategoryBadge(
                            kind = AssetCategoryKind.from(rewardItem),
                            compact = true,
                            languageCode = lang
                        )
                        Text(
                            text = rewardItem.title(lang),
                            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
                            color = colors.inkSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }

            TierActionControl(
                claimed = claimed,
                lockedByPro = lockedByPro,
                canClaim = canClaim,
                busy = busy,
                lang = lang,
                onOpenPaywall = onOpenPaywall,
                onClaim = { onClaimTier(isProTrack) }
            )
        }
    }
}

@Composable
private fun TierActionControl(
    claimed: Boolean,
    lockedByPro: Boolean,
    canClaim: Boolean,
    busy: Boolean,
    lang: String,
    onOpenPaywall: () -> Unit,
    onClaim: () -> Unit
) {
    val colors = Palette.current
    when {
        claimed -> {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .defaultMinSize(minHeight = 40.dp)
                    .clip(CircleShape)
                    .background(colors.sageSoft)
                    .border(BorderStroke(1.dp, colors.waxSage.copy(alpha = 0.65f)), CircleShape)
                    .padding(horizontal = 12.dp, vertical = 6.dp)
            ) {
                Text(
                    text = L10n.text("world.event.claimed", lang),
                    style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
                    color = colors.waxSage,
                    maxLines = 1
                )
            }
        }
        lockedByPro -> {
            StitchedPillButton(
                text = "Pro",
                onClick = onOpenPaywall,
                role = StitchedPillRole.WARM,
                compact = true,
                trailingSticker = UIStickerAsset.BADGE_PRO_CROWN.key
            )
        }
        else -> {
            StitchedPillButton(
                text = L10n.text("world.event.claim", lang),
                onClick = onClaim,
                role = if (canClaim) StitchedPillRole.PRIMARY else StitchedPillRole.CREAM,
                compact = true,
                enabled = canClaim && !busy
            )
        }
    }
}

internal enum class CottageDoorTab {
    MAILBOX,
    FRIENDS
}

@Composable
internal fun CottageDoorHubSheet(
    initialTab: CottageDoorTab,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    friendsTabContent: @Composable () -> Unit,
    onDismiss: () -> Unit
) {
    val lang = LocalLanguageCode.current
    var selectedTab by remember(initialTab) { mutableStateOf(initialTab) }

    val segmentItems = remember(lang, appState.hasUnreadMail) {
        listOf(
            WashiSegmentItem(
                value = CottageDoorTab.MAILBOX,
                title = L10n.text("cottage.door.mailbox", lang),
                badgeDot = appState.hasUnreadMail
            ),
            WashiSegmentItem(
                value = CottageDoorTab.FRIENDS,
                title = L10n.text("cottage.door.friends", lang)
            )
        )
    }

    PenguinModalSheet(
        title = L10n.text("cottage.door.title", lang),
        onDismiss = onDismiss
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            WashiSegmentBar(
                selection = selectedTab,
                items = segmentItems,
                onSelect = { selectedTab = it },
                style = WashiSegmentBarStyle.PAPER_PILL,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp)
            )

            if (selectedTab == CottageDoorTab.MAILBOX) {
                MailboxTabContent(
                    appStore = appStore,
                    appState = appState,
                    callbacks = callbacks,
                    lang = lang
                )
            } else {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 380.dp)
                ) {
                    friendsTabContent()
                }
            }
        }
    }
}

@Composable
private fun MailboxTabContent(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    lang: String
) {
    val context = LocalContext.current
    val colors = Palette.current
    val scope = rememberCoroutineScope()
    val sortedLetters = remember(appState.mailboxLetters) {
        appState.mailboxLetters.sortedByDescending { it.createdAtEpochMillis }
    }

    fun handleClaimLetter(letter: AnnouncementLetter) {
        scope.launch {
            val fishGranted = appStore.claimOrMarkMailboxLetter(letter.id)
            val hasItemGift = !letter.giftItemID.isNullOrBlank()
            if (fishGranted > 0 || hasItemGift) {
                SoundPlayer.play(EditorSFX.FISH_CHIME)
                PeelHaptics.celebrate(context)
                if (fishGranted > 0) {
                    callbacks.onShowToast(
                        L10n.format("fish.shortfall.claimedToast", lang, fishGranted),
                        UIStickerAsset.BADGE_FISH_COIN.key,
                        null,
                        null
                    )
                }
            } else {
                PeelHaptics.soft(context)
            }
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(16.dp),
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp)
    ) {
        if (sortedLetters.isEmpty()) {
            DeckledPaperCard(
                seed = 19,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                EmptyStage(
                    stickerKey = UIStickerAsset.EMPTY_JOURNAL.key,
                    title = L10n.text("world.mailbox.title", lang),
                    body = L10n.text("world.mailbox.empty", lang)
                )
            }
        } else {
            sortedLetters.forEachIndexed { index, letter ->
                MailboxLetterCard(
                    letter = letter,
                    shopItems = appState.shopItems,
                    index = index,
                    lang = lang,
                    onClaimOrMark = { handleClaimLetter(letter) }
                )
            }
        }
        Spacer(modifier = Modifier.height(10.dp))
    }
}

@Composable
private fun MailboxLetterCard(
    letter: AnnouncementLetter,
    shopItems: List<com.peelpage.penguinjournal.core.domain.items.ShopItem>,
    index: Int,
    lang: String,
    onClaimOrMark: () -> Unit
) {
    val colors = Palette.current
    val hasGift = letter.giftFish > 0 || !letter.giftItemID.isNullOrBlank()
    val giftItem = remember(letter.giftItemID, shopItems) {
        letter.giftItemID?.let { id -> shopItems.firstOrNull { it.id == id } }
    }
    val hasUnclaimedGift = hasGift && !letter.giftClaimed
    val isUnreadOrUnclaimed = !letter.isRead || hasUnclaimedGift
    val tapeStyles = listOf(WashiTapeStyle.CORAL, WashiTapeStyle.LAVENDER, WashiTapeStyle.SAGE_GRID)
    val dateLabel = remember(letter.createdAtEpochMillis, lang) {
        formatLetterDate(letter.createdAtEpochMillis, lang)
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = abs(letter.id.hashCode() % 97) + 1,
            containerColor = if (isUnreadOrUnclaimed) colors.butterSoft.copy(alpha = 0.65f) else colors.paperCream,
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                MailboxLetterHeaderRow(
                    title = letter.title(lang),
                    dateLabel = dateLabel,
                    showUnreadDot = isUnreadOrUnclaimed
                )

                Text(
                    text = letter.body(lang),
                    style = PeelTypography.body(sizeSp = 14.5f),
                    color = colors.inkSecondary
                )

                if (hasGift) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (letter.giftFish > 0) {
                            CompactRewardChip(
                                assetKey = UIStickerAsset.BADGE_FISH_COIN.key,
                                kind = AssetCategoryKind.FISH,
                                label = "+${letter.giftFish}",
                                languageCode = lang
                            )
                        }
                        if (giftItem != null) {
                            CompactRewardChip(
                                assetKey = giftItem.assetKey,
                                kind = AssetCategoryKind.from(giftItem),
                                label = giftItem.title(lang),
                                languageCode = lang
                            )
                        }
                    }
                }

                if (isUnreadOrUnclaimed) {
                    MailboxLetterActionButton(
                        letter = letter,
                        hasUnclaimedGift = hasUnclaimedGift,
                        lang = lang,
                        onClaimOrMark = onClaimOrMark
                    )
                }
            }
        }

        WashiTapeStrip(
            style = tapeStyles[index % tapeStyles.size],
            width = 66.dp,
            height = 16.dp,
            rotationDegrees = if (index % 2 == 0) -1.8f else 1.6f,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = 18.dp, y = (-6).dp)
        )
    }
}

@Composable
private fun MailboxLetterHeaderRow(
    title: String,
    dateLabel: String,
    showUnreadDot: Boolean
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        if (showUnreadDot) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(colors.coral)
            )
        }
        Text(
            text = title,
            style = PeelTypography.cardTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Text(
            text = dateLabel,
            style = PeelTypography.caption(sizeSp = 12f),
            color = colors.inkTertiary,
            maxLines = 1
        )
    }
}

@Composable
private fun MailboxLetterActionButton(
    letter: AnnouncementLetter,
    hasUnclaimedGift: Boolean,
    lang: String,
    onClaimOrMark: () -> Unit
) {
    if (hasUnclaimedGift) {
        val giftLabel = if (letter.giftFish > 0) {
            L10n.format("world.mailbox.claimGift", lang, letter.giftFish)
        } else {
            L10n.text("world.mailbox.claimItemGift", lang)
        }
        StitchedPillButton(
            text = giftLabel,
            onClick = onClaimOrMark,
            role = StitchedPillRole.PRIMARY,
            compact = true,
            trailingSticker = if (letter.giftFish > 0) UIStickerAsset.BADGE_FISH_COIN.key else null
        )
    } else {
        StitchedPillButton(
            text = L10n.text("world.mailbox.markRead", lang),
            onClick = onClaimOrMark,
            role = StitchedPillRole.CREAM,
            compact = true
        )
    }
}

private fun formatLetterDate(epochMillis: Long, lang: String): String =
    runCatching {
        val zdt = Instant.ofEpochMilli(epochMillis).atZone(ZoneId.systemDefault())
        DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
            .withLocale(L10n.localeFor(lang))
            .format(zdt)
    }.getOrDefault("")

@Composable
internal fun FriendCottageVisitSheet(
    friend: FriendRecord,
    appState: PeelAppState,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()
    var hostBounceAnim by remember { mutableStateOf<PenguinAnimState?>(null) }
    var lampBoost by remember { mutableStateOf(false) }

    fun handleTapPenguin() {
        PeelHaptics.soft(context)
        hostBounceAnim = PenguinAnimState.HAPPY_BOUNCE
        scope.launch {
            delay(1200L)
            hostBounceAnim = null
        }
    }

    PenguinModalSheet(
        title = L10n.text("social.friends.visitTitle", lang),
        onDismiss = onDismiss
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 14.dp)
        ) {
            DeckledPaperCard(
                seed = 79,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 18.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    FriendVisitRoomViewport(
                        friend = friend,
                        appState = appState,
                        lampBoost = lampBoost,
                        hostBounceAnim = hostBounceAnim,
                        onToggleLamp = { lampBoost = !lampBoost },
                        onTapPenguin = ::handleTapPenguin
                    )
                    Text(
                        text = "${friend.penguin.name} (${friend.displayCode})",
                        style = PeelTypography.sectionTitle,
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }

            WashiTapeStrip(
                style = WashiTapeStyle.BUTTER,
                width = 92.dp,
                height = 18.dp,
                rotationDegrees = -1.5f,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .offset(y = (-7).dp)
            )
        }
    }
}

@Composable
private fun FriendVisitRoomViewport(
    friend: FriendRecord,
    appState: PeelAppState,
    lampBoost: Boolean,
    hostBounceAnim: PenguinAnimState?,
    onToggleLamp: () -> Unit,
    onTapPenguin: () -> Unit
) {
    val colors = Palette.current
    val friendStage = PenguinLeveling.stage(friend.penguin.level)
    val friendWavePose = remember { SkeletonClipEvaluator.staticPose(PenguinAnimState.WAVING) }
    val viewportShape = RoundedCornerShape(22.dp)

    Box(
        contentAlignment = Alignment.BottomEnd,
        modifier = Modifier
            .fillMaxWidth()
            .height(242.dp)
            .shadow(4.dp, viewportShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(viewportShape)
            .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), viewportShape)
    ) {
        RoomSceneContent(
            layout = friend.penguin.room,
            penguinState = appState.penguinState,
            fullnessTier = appState.fullnessTier,
            latestMoodStickerId = "stk_mood_happy",
            recentMonthMoodIds = listOf("stk_mood_happy", "stk_mood_star"),
            hasUnreadMail = false,
            visitingFriend = null,
            isPreviewStage = true,
            isOccluded = false,
            topContentInset = 8.dp,
            lampBoost = lampBoost,
            overrideAnimState = hostBounceAnim,
            activeSpeechLine = null,
            floatingPillText = null,
            floatingPillIsGolden = false,
            floatingPillIsFeedNudge = false,
            onTapFloatingPill = null,
            onTapLamp = onToggleLamp,
            onTapDoor = {},
            onTapShelfJar = {},
            onTapDesk = {},
            onTapVisitingFriend = {},
            onTapAdventurePenguin = {},
            onTapPenguin = onTapPenguin,
            onPetPenguinTick = {},
            onDropPenguin = {},
            modifier = Modifier.fillMaxSize()
        )

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(3.dp),
            modifier = Modifier.padding(end = 22.dp, bottom = 12.dp)
        ) {
            PenguinRigView(
                pose = friendWavePose,
                state = PenguinAnimState.WAVING,
                outfitSlots = friend.penguin.outfit,
                stage = friendStage,
                size = 78.dp,
                turnScaleX = -1f,
                showGroundShadow = true
            )
            Box(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.paperCream.copy(alpha = 0.92f))
                    .border(0.8.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                    .padding(horizontal = 8.dp, vertical = 2.5.dp)
            ) {
                Text(
                    text = friend.penguin.name,
                    style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1
                )
            }
        }
    }
}
