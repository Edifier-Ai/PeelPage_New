package com.peelpage.penguinjournal.feature.penguin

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
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.ParentDataModifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.supabase.FriendRecord
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinAvatar
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigView
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAdventureState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinCare
import com.peelpage.penguinjournal.core.domain.penguin.PenguinFullnessTier
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinMood
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonClipEvaluator
import com.peelpage.penguinjournal.core.domain.world.AdventureEngine
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import com.peelpage.penguinjournal.core.domain.world.RoomLayoutHelper
import com.peelpage.penguinjournal.core.domain.world.RoomSlot
import com.peelpage.penguinjournal.core.domain.world.WorldAtmosphere
import kotlinx.coroutines.isActive
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@Composable
fun RoomSceneCanvas(
    layout: PenguinRoomLayout,
    penguinState: PenguinState,
    fullnessTier: PenguinFullnessTier,
    latestMoodStickerId: String?,
    hasUnreadMail: Boolean,
    visitingFriend: FriendRecord?,
    isPreviewStage: Boolean,
    lampBoost: Boolean,
    activeSpeechLine: String?,
    floatingPillText: String?,
    onTapLamp: () -> Unit,
    onTapDoor: () -> Unit,
    onTapShelfJar: () -> Unit,
    onTapDesk: () -> Unit,
    onTapVisitingFriend: (FriendRecord) -> Unit,
    onTapAdventurePenguin: () -> Unit,
    onTapPenguin: () -> Unit,
    onPetPenguinTick: () -> Unit,
    onDropPenguin: () -> Unit,
    modifier: Modifier = Modifier
) {
    RoomSceneContent(
        layout = layout,
        penguinState = penguinState,
        fullnessTier = fullnessTier,
        latestMoodStickerId = latestMoodStickerId,
        recentMonthMoodIds = listOfNotNull(latestMoodStickerId),
        hasUnreadMail = hasUnreadMail,
        visitingFriend = visitingFriend,
        isPreviewStage = isPreviewStage,
        isOccluded = false,
        topContentInset = if (isPreviewStage) 8.dp else 0.dp,
        lampBoost = lampBoost,
        overrideAnimState = null,
        activeSpeechLine = activeSpeechLine,
        floatingPillText = floatingPillText,
        floatingPillIsGolden = fullnessTier == PenguinFullnessTier.ENERGIZED,
        floatingPillIsFeedNudge = false,
        onTapFloatingPill = null,
        onTapLamp = onTapLamp,
        onTapDoor = onTapDoor,
        onTapShelfJar = onTapShelfJar,
        onTapDesk = onTapDesk,
        onTapVisitingFriend = onTapVisitingFriend,
        onTapAdventurePenguin = onTapAdventurePenguin,
        onTapPenguin = onTapPenguin,
        onPetPenguinTick = onPetPenguinTick,
        onDropPenguin = onDropPenguin,
        modifier = modifier
    )
}

@Composable
internal fun RoomSceneContent(
    layout: PenguinRoomLayout,
    penguinState: PenguinState,
    fullnessTier: PenguinFullnessTier,
    latestMoodStickerId: String?,
    recentMonthMoodIds: List<String>,
    hasUnreadMail: Boolean,
    visitingFriend: FriendRecord?,
    isPreviewStage: Boolean,
    isOccluded: Boolean,
    topContentInset: Dp,
    lampBoost: Boolean,
    overrideAnimState: PenguinAnimState?,
    activeSpeechLine: String?,
    floatingPillText: String?,
    floatingPillIsGolden: Boolean,
    floatingPillIsFeedNudge: Boolean,
    onTapFloatingPill: (() -> Unit)?,
    onTapLamp: () -> Unit,
    onTapDoor: () -> Unit,
    onTapShelfJar: () -> Unit,
    onTapDesk: () -> Unit,
    onTapVisitingFriend: (FriendRecord) -> Unit,
    onTapAdventurePenguin: () -> Unit,
    onTapPenguin: () -> Unit,
    onPetPenguinTick: () -> Unit,
    onDropPenguin: () -> Unit,
    modifier: Modifier = Modifier,
    timeTick: Int = 0
) {
    val context = LocalContext.current
    val colors = Palette.current
    val quiet = LocalQuietMode.current || penguinState.quietMode
    val reduceMotion = PeelMotion.isSystemReduceMotionEnabled(context)
    val animationsEnabled = !isOccluded && PeelMotion.allowsAmbientMotion(reduceMotion, quiet)
    val atmosphere = remember(latestMoodStickerId, timeTick) {
        WorldAtmosphere.evaluate(System.currentTimeMillis(), latestMoodStickerId)
    }

    BoxWithConstraints(modifier = modifier.clipToBounds()) {
        val w = maxWidth
        val h = maxHeight
        val usableTop = topContentInset
        val sceneH = maxOf(if (isPreviewStage) 164.dp else 280.dp, h - usableTop)
        val floorTopY = usableTop + sceneH * 0.655f
        val floorH = maxOf(
            if (isPreviewStage) 72.dp else 120.dp,
            h - floorTopY + (if (isPreviewStage) 16.dp else 26.dp)
        )

        val unit = minOf(w, sceneH * (if (isPreviewStage) 0.94f else 0.86f))
        val windowW = unit * 0.385f
        val windowH = windowW * (768f / 602f)
        val doorW = unit * 0.272f
        val doorH = doorW * (768f / 426f)
        val shelfW = unit * 0.225f
        val shelfH = shelfW * (293f / 512f)
        val jarW = unit * 0.098f
        val jarH = jarW * (512f / 333f)
        val deskW = unit * 0.255f
        val deskH = deskW * (640f / 621f)
        val lampW = unit * 0.21f
        val lampH = lampW * (640f / 382f)
        val rugW = minOf(w * 0.72f, unit * 0.71f)
        val rugH = rugW * (368f / 768f)
        val pipSize = if (isPreviewStage) {
            (unit * 0.425f).coerceIn(76.dp, 114.dp)
        } else {
            (unit * 0.415f).coerceIn(136.dp, 172.dp)
        }

        val plantAsset = resolveRoomDecorAssetKey(RoomLayoutHelper.equippedItem(layout, RoomSlot.PLANT))
        val keepsakeAsset = resolveRoomDecorAssetKey(RoomLayoutHelper.equippedItem(layout, RoomSlot.KEEPSAKE))

        SceneStageLayout(modifier = Modifier.fillMaxSize()) {
            WallLayer(
                wallpaperId = layout.wallpaper,
                phase = atmosphere.dayPhase,
                width = w,
                height = floorTopY + 18.dp
            )

            FloorLayer(
                floorId = layout.floor,
                width = w,
                height = floorH,
                modifier = Modifier.sceneCenter(0.5f, floorTopY + floorH * 0.5f - 6.dp)
            )

            WindowAssembly(
                windowId = layout.window,
                isAuroraWall = layout.wallpaper == "decor_wallpaper_aurora",
                atmosphere = atmosphere,
                animationsEnabled = animationsEnabled,
                width = windowW,
                height = windowH,
                modifier = Modifier.sceneCenter(0.265f, usableTop + sceneH * 0.41f)
            )

            DoorAssembly(
                hasUnreadMail = hasUnreadMail,
                isPreviewStage = isPreviewStage,
                width = doorW,
                height = doorH,
                onTapDoor = onTapDoor,
                modifier = Modifier.sceneCenter(0.915f, usableTop + sceneH * 0.525f)
            )

            ShelfAndJarAssembly(
                shelfItemId = RoomLayoutHelper.equippedItem(layout, RoomSlot.SHELF),
                recentMonthMoodIds = recentMonthMoodIds,
                isPreviewStage = isPreviewStage,
                shelfW = shelfW,
                shelfH = shelfH,
                jarW = jarW,
                jarH = jarH,
                onTapShelfJar = onTapShelfJar,
                modifier = Modifier.sceneCenter(0.665f, usableTop + sceneH * 0.435f)
            )

            DeskAssembly(
                deskItemId = RoomLayoutHelper.equippedItem(layout, RoomSlot.DESK),
                isPreviewStage = isPreviewStage,
                width = deskW,
                height = deskH,
                onTapDesk = onTapDesk,
                modifier = Modifier.sceneCenter(0.665f, usableTop + sceneH * 0.61f)
            )

            if (plantAsset != null) {
                FloorPropLayer(
                    assetKey = plantAsset,
                    side = unit * 0.195f,
                    shadowWidth = unit * 0.145f,
                    shadowHeight = unit * 0.042f,
                    modifier = Modifier.sceneCenter(0.352f, floorTopY + sceneH * 0.018f)
                )
            }

            if (keepsakeAsset != null) {
                val side = unit * 0.165f
                FloorPropLayer(
                    assetKey = keepsakeAsset,
                    side = side,
                    shadowWidth = side * 0.72f,
                    shadowHeight = side * 0.22f,
                    modifier = Modifier.sceneCenter(0.785f, floorTopY + sceneH * 0.032f)
                )
            }

            RugLayer(
                rugItemId = RoomLayoutHelper.equippedItem(layout, RoomSlot.RUG),
                width = rugW,
                height = rugH,
                modifier = Modifier.sceneCenter(0.50f, usableTop + sceneH * 0.835f)
            )

            MushroomLampAssembly(
                lampItemId = RoomLayoutHelper.equippedItem(layout, RoomSlot.LAMP),
                isAuroraWall = layout.wallpaper == "decor_wallpaper_aurora",
                phase = atmosphere.dayPhase,
                lampBoost = lampBoost,
                animationsEnabled = animationsEnabled,
                width = lampW,
                height = lampH,
                onTapLamp = onTapLamp,
                modifier = Modifier.sceneCenter(0.125f, usableTop + sceneH * 0.675f)
            )

            if (visitingFriend != null && !isPreviewStage) {
                VisitingFriendView(
                    friend = visitingFriend,
                    size = minOf(82.dp, unit * 0.205f),
                    animationsEnabled = animationsEnabled,
                    onTap = { onTapVisitingFriend(visitingFriend) },
                    modifier = Modifier.sceneCenter(0.765f, usableTop + sceneH * 0.815f)
                )
            }

            PipCenterpieceLayer(
                penguinState = penguinState,
                fullnessTier = fullnessTier,
                isPreviewStage = isPreviewStage,
                hasVisitingFriend = visitingFriend != null && !isPreviewStage,
                animationsEnabled = animationsEnabled,
                overrideAnimState = overrideAnimState,
                roomWidth = w,
                pipSize = pipSize,
                timeTick = timeTick,
                onTapAdventurePenguin = onTapAdventurePenguin,
                onTapPenguin = onTapPenguin,
                onPetPenguinTick = onPetPenguinTick,
                onDropPenguin = onDropPenguin,
                modifier = Modifier.sceneCenter(0.50f, usableTop + sceneH * 0.695f)
            )

            if (!floatingPillText.isNullOrBlank() && !isPreviewStage) {
                val pillY = maxOf(usableTop + 44.dp, usableTop + sceneH * 0.695f - pipSize * 0.58f)
                CottageFloatingFeedbackPill(
                    text = floatingPillText,
                    isGolden = floatingPillIsGolden,
                    isInteractiveFeedNudge = floatingPillIsFeedNudge,
                    onClick = onTapFloatingPill,
                    modifier = Modifier.sceneCenter(0.50f, pillY)
                )
            }

            if (colors.isDark && layout.wallpaper != "decor_wallpaper_aurora") {
                NocturnalCabinLightOverlay(
                    width = w,
                    height = h,
                    usableTop = usableTop,
                    sceneH = sceneH
                )
            }

            val trimmedSpeech = activeSpeechLine?.trim().orEmpty()
            if (trimmedSpeech.isNotEmpty()) {
                val bubbleMaxW = minOf(if (isPreviewStage) 176.dp else 236.dp, w * 0.64f)
                val bubbleY = usableTop + sceneH * (if (isPreviewStage) 0.255f else 0.285f)
                val bubbleScale = if (isPreviewStage) 0.88f else 1f
                CottagePipSpeechBubble(
                    text = trimmedSpeech,
                    tailHorizontalFraction = 0.52f,
                    modifier = Modifier
                        .sceneCenter(0.49f, bubbleY)
                        .widthIn(max = bubbleMaxW)
                        .graphicsLayer {
                            scaleX = bubbleScale
                            scaleY = bubbleScale
                        }
                )
            }
        }
    }
}

private class ScenePositionData(
    val cxFraction: Float,
    val cyDp: Dp
) : ParentDataModifier {
    override fun Density.modifyParentData(parentData: Any?): Any = this@ScenePositionData
}

private fun Modifier.sceneCenter(cxFraction: Float, cyDp: Dp): Modifier =
    this.then(ScenePositionData(cxFraction, cyDp))

@Composable
private fun SceneStageLayout(
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit
) {
    Layout(content = content, modifier = modifier) { measurables, constraints ->
        val width = constraints.maxWidth
        val height = constraints.maxHeight
        val loose = constraints.copy(minWidth = 0, minHeight = 0)
        val measured = measurables.map { measurable ->
            val pos = measurable.parentData as? ScenePositionData
            measurable.measure(loose) to pos
        }
        layout(width, height) {
            for ((placeable, pos) in measured) {
                if (pos == null) {
                    placeable.place(0, 0)
                } else {
                    val cx = width * pos.cxFraction
                    val cy = pos.cyDp.toPx()
                    placeable.place(
                        x = (cx - placeable.width * 0.5f).roundToInt(),
                        y = (cy - placeable.height * 0.5f).roundToInt()
                    )
                }
            }
        }
    }
}

internal fun resolveRoomDecorAssetKey(itemId: String?): String? {
    val clean = itemId?.trim().orEmpty()
    if (clean.isEmpty()) return null
    return when (clean) {
        "gacha_aurora_seal" -> "stk_item_gacha_seal"
        "gacha_snow_globe" -> "stk_item_gacha_globe"
        "gacha_polaroid_aurora" -> "stk_item_gacha_frame"
        "gacha_star_lantern" -> "stk_decor_slot_lantern"
        "gacha_igloo_teapot" -> "stk_item_gacha_teapot"
        "gacha_wooden_sled" -> "stk_item_gacha_sled"
        "gacha_message_bottle" -> "stk_item_gacha_bottle"
        "gacha_music_carousel" -> "stk_item_gacha_carousel"
        "gacha_celestial_orrery" -> "stk_item_gacha_orrery"
        "gacha_crystal_igloo" -> "stk_decor_window_crystal"
        "pro_monthly_gift_item" -> "stk_item_pro_monthly_gift"
        "item_aurora_snow_charm" -> "stk_decor_slot_aurora_charm"
        else -> if (clean.startsWith("stk_")) clean else "stk_$clean"
    }
}

@Composable
private fun WallLayer(
    wallpaperId: String,
    phase: DayPhase,
    width: Dp,
    height: Dp
) {
    val context = LocalContext.current
    val colors = Palette.current
    val isAuroraWall = wallpaperId == "decor_wallpaper_aurora"
    val isNocturnalWood = !isAuroraWall && colors.isDark
    val wallAsset = when (wallpaperId) {
        "decor_wallpaper_aurora" -> "scene_wall_aurora"
        "decor_wallpaper_cozy_wood" -> "scene_wall_cozy_wood"
        "decor_wallpaper_sage" -> "scene_wall_sage"
        else -> "scene_wall_wood"
    }
    val wallBmp = remember(context, wallAsset) {
        AssetBitmapCache.load(context, wallAsset) ?: AssetBitmapCache.load(context, "scene_wall_wood")
    }

    Box(modifier = Modifier.size(width = width, height = height)) {
        if (wallBmp != null) {
            Image(
                bitmap = wallBmp,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                alignment = Alignment.BottomCenter,
                colorFilter = if (isNocturnalWood) {
                    ColorFilter.tint(Color(0xFF8C7B99), BlendMode.Modulate)
                } else {
                    null
                },
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(if (isAuroraWall) colors.ink else colors.paperCream)
            )
        }

        if (isNocturnalWood) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(
                                Color(0xFF141221).copy(alpha = 0.62f),
                                Color(0xFF1C1726).copy(alpha = 0.46f),
                                Color(0xFF211A24).copy(alpha = 0.40f)
                            )
                        )
                    )
            )
        } else {
            val tintBrush = wallTimeBrush(colors, phase)
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer { alpha = if (isAuroraWall) 0.35f else 1f }
                    .background(tintBrush)
            )
        }
    }
}

private fun wallTimeBrush(colors: PeelColors, phase: DayPhase): Brush = when (phase) {
    DayPhase.DAWN -> Brush.verticalGradient(
        listOf(colors.lavenderSoft.copy(alpha = 0.14f), colors.cottageGlow.copy(alpha = 0.08f))
    )
    DayPhase.MORNING, DayPhase.AFTERNOON -> Brush.linearGradient(
        listOf(colors.cottageGlow.copy(alpha = 0.06f), Color.Transparent)
    )
    DayPhase.EVENING -> Brush.verticalGradient(
        listOf(colors.lavender.copy(alpha = 0.12f), colors.cottageGlow.copy(alpha = 0.10f))
    )
    DayPhase.NIGHT -> Brush.verticalGradient(
        listOf(colors.ink.copy(alpha = 0.11f), colors.lavender.copy(alpha = 0.08f), Color.Transparent)
    )
}

@Composable
private fun FloorLayer(
    floorId: String,
    width: Dp,
    height: Dp,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val floorAsset = when (floorId) {
        "decor_floor_ice" -> "scene_floor_ice"
        "decor_floor_terracotta" -> "scene_floor_terracotta"
        else -> "scene_floor_oak"
    }
    val floorBmp = remember(context, floorAsset) {
        AssetBitmapCache.load(context, floorAsset) ?: AssetBitmapCache.load(context, "scene_floor_oak")
    }

    Box(modifier = modifier.size(width = width, height = height)) {
        if (floorBmp != null) {
            Image(
                bitmap = floorBmp,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                alignment = Alignment.TopCenter,
                colorFilter = if (colors.isDark) {
                    ColorFilter.tint(Color(0xFF947A70), BlendMode.Modulate)
                } else {
                    null
                },
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(colors.woodWarm)
            )
        }

        if (colors.isDark) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                drawRect(
                    brush = Brush.verticalGradient(
                        listOf(
                            Color(0xFF1C171F).copy(alpha = 0.42f),
                            Color(0xFF141217).copy(alpha = 0.62f)
                        )
                    )
                )
                drawRect(
                    brush = Brush.radialGradient(
                        colors = listOf(
                            colors.cottageGlow.copy(alpha = 0.22f),
                            colors.fish.copy(alpha = 0.08f),
                            Color.Transparent
                        ),
                        center = Offset(size.width * 0.24f, size.height * 0.28f),
                        radius = max(16f, size.width * 0.55f)
                    ),
                    blendMode = BlendMode.Screen
                )
            }
        } else if (floorId == "decor_floor_oak") {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.linearGradient(
                            listOf(
                                colors.cottageGlow.copy(alpha = 0.16f),
                                colors.fish.copy(alpha = 0.06f),
                                Color.Transparent
                            )
                        )
                    )
            )
        }
    }
}

@Composable
private fun WindowAssembly(
    windowId: String,
    isAuroraWall: Boolean,
    atmosphere: WorldAtmosphere,
    animationsEnabled: Boolean,
    width: Dp,
    height: Dp,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val isPorthole = windowId == "decor_window_porthole"
    val portholeSide = minOf(width * 1.08f, height * 0.88f)
    val darkFilter = remember(colors.isDark) {
        if (colors.isDark) ColorFilter.tint(Color(0xFFCCBDB8), BlendMode.Modulate) else null
    }
    val a11yDesc = "${L10n.text("cottage.a11y.window", lang)}, " +
        "${L10n.text(atmosphere.dayPhase.titleKey, lang)}, " +
        L10n.text(atmosphere.weather.titleKey, lang)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = width, height = height)
            .semantics { contentDescription = a11yDesc }
    ) {
        if (isPorthole) {
            CottageWindowSkyView(
                atmosphere = atmosphere,
                animated = animationsEnabled,
                showExtraAurora = isAuroraWall,
                modifier = Modifier
                    .size(portholeSide * 0.61f)
                    .clip(CircleShape)
            )
            val portholeBmp = remember(context) {
                AssetBitmapCache.load(context, "scene_window_porthole")
                    ?: AssetBitmapCache.loadStrippedDecor(context, "stk_decor_window_porthole")
            }
            if (portholeBmp != null) {
                Image(
                    bitmap = portholeBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    colorFilter = darkFilter,
                    modifier = Modifier.size(portholeSide)
                )
            }
        } else {
            ArchedWindowContent(
                windowId = windowId,
                isAuroraWall = isAuroraWall,
                atmosphere = atmosphere,
                animationsEnabled = animationsEnabled,
                darkFilter = darkFilter,
                width = width,
                height = height
            )
        }
    }
}

@Composable
private fun ArchedWindowContent(
    windowId: String,
    isAuroraWall: Boolean,
    atmosphere: WorldAtmosphere,
    animationsEnabled: Boolean,
    darkFilter: ColorFilter?,
    width: Dp,
    height: Dp
) {
    val context = LocalContext.current
    val colors = Palette.current
    val archBmp = remember(context) { AssetBitmapCache.load(context, "scene_window_arch") }

    Box(contentAlignment = Alignment.Center, modifier = Modifier.size(width = width, height = height)) {
        CottageWindowSkyView(
            atmosphere = atmosphere,
            animated = animationsEnabled,
            showExtraAurora = isAuroraWall,
            modifier = Modifier
                .fillMaxSize()
                .clip(CottageArchWindowPaneShape)
        )
        if (windowId == "decor_window_stained") {
            CottageStainedGlassArchOverlay(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(CottageArchWindowPaneShape)
            )
        }
        if (archBmp != null) {
            Image(
                bitmap = archBmp,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = darkFilter,
                modifier = Modifier.fillMaxSize()
            )
        }
        if (windowId == "decor_window_arch" || windowId == "gacha_crystal_igloo") {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(width * 0.32f)
                    .offset(x = -width * 0.14f, y = -height * 0.16f)
                    .drawBehind {
                        drawCircle(
                            brush = Brush.radialGradient(
                                listOf(colors.cottageGlow.copy(alpha = 0.65f), Color.Transparent)
                            ),
                            radius = size.minDimension * 0.5f
                        )
                    }
            ) {
                StickerArtwork(
                    assetKey = "stk_decor_window_crystal",
                    size = width * 0.24f,
                    strippedWhiteBorder = true
                )
            }
        }
    }
}

@Composable
private fun DoorAssembly(
    hasUnreadMail: Boolean,
    isPreviewStage: Boolean,
    width: Dp,
    height: Dp,
    onTapDoor: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val doorBmp = remember(context) { AssetBitmapCache.load(context, "scene_door_mailbox") }
    val darkFilter = remember(colors.isDark) {
        if (colors.isDark) ColorFilter.tint(Color(0xFFC7B8B3), BlendMode.Modulate) else null
    }
    val doorDesc = L10n.text("cottage.a11y.door", lang)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = maxOf(44.dp, width), height = maxOf(44.dp, height))
            .then(
                if (!isPreviewStage) {
                    Modifier
                        .semantics {
                            role = Role.Button
                            contentDescription = doorDesc
                        }
                        .clickable {
                            PeelHaptics.soft(context, 0.7f)
                            onTapDoor()
                        }
                } else {
                    Modifier
                }
            )
    ) {
        if (doorBmp != null) {
            Image(
                bitmap = doorBmp,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = darkFilter,
                modifier = Modifier.size(width = width, height = height)
            )
        }
        if (hasUnreadMail && !isPreviewStage) {
            Box(
                modifier = Modifier
                    .offset(x = width * 0.05f, y = height * 0.05f)
                    .size(11.dp)
                    .shadow(2.dp, CircleShape)
                    .clip(CircleShape)
                    .background(colors.coral)
                    .border(1.8.dp, colors.paperCream, CircleShape)
            )
        }
    }
}

@Composable
private fun ShelfAndJarAssembly(
    shelfItemId: String,
    recentMonthMoodIds: List<String>,
    isPreviewStage: Boolean,
    shelfW: Dp,
    shelfH: Dp,
    jarW: Dp,
    jarH: Dp,
    onTapShelfJar: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val flight = LocalFlightController.current
    val customShelfAsset = resolveRoomDecorAssetKey(shelfItemId)
    val jarDesc = L10n.text("cottage.a11y.moodJar", lang)
    val darkFilter = remember(colors.isDark) {
        if (colors.isDark) ColorFilter.tint(Color(0xFFC9BCB8), BlendMode.Modulate) else null
    }

    val clickMod = if (!isPreviewStage) {
        Modifier
            .flightAnchor(FlightAnchorID.MOOD_JAR, flight)
            .semantics {
                role = Role.Button
                contentDescription = jarDesc
            }
            .clickable {
                PeelHaptics.soft(context, 0.65f)
                onTapShelfJar()
            }
    } else {
        Modifier
    }

    Box(
        contentAlignment = Alignment.BottomCenter,
        modifier = modifier.size(width = maxOf(shelfW * 1.24f, 44.dp), height = shelfH + jarH * 0.72f)
    ) {
        if (customShelfAsset != null) {
            Box(
                contentAlignment = Alignment.BottomCenter,
                modifier = clickMod
                    .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
                    .offset(y = -shelfH * 0.04f)
            ) {
                StickerArtwork(
                    assetKey = customShelfAsset,
                    size = shelfW * 1.24f,
                    strippedWhiteBorder = true,
                    modifier = Modifier.graphicsLayer { scaleX = -1f }
                )
                StickerArtwork(
                    assetKey = "stk_decor_slot_aurora_charm",
                    size = jarW * 0.58f,
                    strippedWhiteBorder = true,
                    modifier = Modifier.offset(x = shelfW * 0.34f, y = jarH * 0.14f)
                )
            }
        } else {
            val shelfBmp = remember(context) { AssetBitmapCache.load(context, "scene_wall_shelf") }
            if (shelfBmp != null) {
                Image(
                    bitmap = shelfBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    colorFilter = darkFilter,
                    modifier = Modifier
                        .size(width = shelfW, height = shelfH)
                        .graphicsLayer { scaleX = -1f }
                )
            }
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .offset(x = -shelfW * 0.06f, y = -shelfH * 0.45f)
                    .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
                    .then(clickMod)
            ) {
                MiniShelfMoodJar(moodIds = recentMonthMoodIds, width = jarW, height = jarH)
            }
        }
    }
}

@Composable
private fun MiniShelfMoodJar(
    moodIds: List<String>,
    width: Dp,
    height: Dp
) {
    val context = LocalContext.current
    val colors = Palette.current
    val jarBmp = remember(context) { AssetBitmapCache.load(context, "obj_mood_jar") }
    val slots = remember {
        listOf(
            Triple(-0.18f, 0.26f, -12f),
            Triple(0.15f, 0.28f, 10f),
            Triple(0.00f, 0.14f, -5f),
            Triple(-0.14f, 0.04f, 14f),
            Triple(0.16f, 0.05f, -10f)
        )
    }
    val displayed = moodIds.take(5)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier.size(width = width, height = height)
    ) {
        Box(
            modifier = Modifier
                .offset(y = height * 0.12f)
                .size(width = width * 0.72f, height = height * 0.62f)
                .clip(RoundedCornerShape(width * 0.26f))
                .background(colors.paperCream.copy(alpha = 0.45f))
        )
        displayed.forEachIndexed { index, stickerId ->
            val (sx, sy, rot) = slots[index % slots.size]
            StickerArtwork(
                assetKey = stickerId,
                size = width * 0.34f,
                modifier = Modifier
                    .offset(x = width * sx, y = height * sy)
                    .graphicsLayer { rotationZ = rot }
            )
        }
        if (jarBmp != null) {
            Image(
                bitmap = jarBmp,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}

@Composable
private fun DeskAssembly(
    deskItemId: String,
    isPreviewStage: Boolean,
    width: Dp,
    height: Dp,
    onTapDesk: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val customDeskAsset = resolveRoomDecorAssetKey(deskItemId)
    val defaultDeskBmp = remember(context) { AssetBitmapCache.load(context, "scene_desk_journal") }
    val darkFilter = remember(colors.isDark) {
        if (colors.isDark) ColorFilter.tint(Color(0xFFCCBDB8), BlendMode.Modulate) else null
    }
    val deskDesc = L10n.text("cottage.a11y.desk", lang)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = maxOf(44.dp, width * 1.04f), height = maxOf(44.dp, height * 1.04f))
            .then(
                if (!isPreviewStage) {
                    Modifier
                        .semantics {
                            role = Role.Button
                            contentDescription = deskDesc
                        }
                        .clickable {
                            PeelHaptics.soft(context, 0.7f)
                            onTapDesk()
                        }
                } else {
                    Modifier
                }
            )
    ) {
        if (customDeskAsset != null) {
            StickerArtwork(
                assetKey = customDeskAsset,
                size = maxOf(width, height) * 1.04f,
                strippedWhiteBorder = true,
                modifier = Modifier.offset(y = height * 0.04f)
            )
        } else if (defaultDeskBmp != null) {
            Image(
                bitmap = defaultDeskBmp,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = darkFilter,
                modifier = Modifier.size(width = width, height = height)
            )
        }
    }
}

@Composable
private fun FloorPropLayer(
    assetKey: String,
    side: Dp,
    shadowWidth: Dp,
    shadowHeight: Dp,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.BottomCenter,
        modifier = modifier.size(side)
    ) {
        Canvas(
            modifier = Modifier
                .size(width = shadowWidth, height = shadowHeight)
                .offset(y = -side * 0.03f)
        ) {
            drawOval(color = colors.shadow.copy(alpha = 0.19f))
        }
        StickerArtwork(
            assetKey = assetKey,
            size = side,
            strippedWhiteBorder = true
        )
    }
}

@Composable
private fun RugLayer(
    rugItemId: String,
    width: Dp,
    height: Dp,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val customRugAsset = resolveRoomDecorAssetKey(rugItemId)
    val defaultRugBmp = remember(context) { AssetBitmapCache.load(context, "scene_rug_sage") }
    val darkFilter = remember(colors.isDark) {
        if (colors.isDark) ColorFilter.tint(Color(0xFFD1C9C7), BlendMode.Modulate) else null
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier.size(width = width, height = height)
    ) {
        if (customRugAsset != null) {
            val customBmp = remember(context, customRugAsset) {
                AssetBitmapCache.loadStrippedDecor(context, customRugAsset)
            }
            if (customBmp != null) {
                Image(
                    bitmap = customBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    colorFilter = darkFilter,
                    modifier = Modifier.size(width = width * 1.06f, height = height * 1.06f)
                )
            } else {
                StickerArtwork(assetKey = customRugAsset, size = width, strippedWhiteBorder = true)
            }
        } else if (defaultRugBmp != null) {
            Image(
                bitmap = defaultRugBmp,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = darkFilter,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Canvas(modifier = Modifier.fillMaxSize()) {
                drawOval(color = colors.sageSoft)
            }
        }
    }
}

@Composable
private fun MushroomLampAssembly(
    lampItemId: String,
    isAuroraWall: Boolean,
    phase: DayPhase,
    lampBoost: Boolean,
    animationsEnabled: Boolean,
    width: Dp,
    height: Dp,
    onTapLamp: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val quiet = LocalQuietMode.current
    val customLampAsset = resolveRoomDecorAssetKey(lampItemId)
    val hasCustomLamp = customLampAsset != null
    val isWarmPhase = phase == DayPhase.EVENING || phase == DayPhase.NIGHT || phase == DayPhase.DAWN

    val pulseScale = if (animationsEnabled) {
        val transition = rememberInfiniteTransition(label = "lampHaloBreath")
        val anim by transition.animateFloat(
            initialValue = 0.95f,
            targetValue = 1.12f,
            animationSpec = infiniteRepeatable(tween(3100), RepeatMode.Reverse),
            label = "lampScale"
        )
        anim
    } else {
        1f
    }
    val boostScale by animateFloatAsState(
        targetValue = if (lampBoost) 1.12f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quiet),
        label = "lampBoostScale"
    )

    val baseAlpha = (if (isWarmPhase || isAuroraWall || colors.isDark) 0.98f else 0.72f) +
        (if (hasCustomLamp) 0.12f else 0f) +
        (if (lampBoost) 0.14f else 0f)
    val haloScale = pulseScale * boostScale *
        (if (hasCustomLamp) 1.08f else 1f) *
        (if (colors.isDark) 1.08f else 1f)

    val mushroomBmp = remember(context) { AssetBitmapCache.load(context, "scene_lamp_mushroom") }
    val lampDesc = L10n.text("cottage.a11y.lamp", lang)

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = maxOf(44.dp, width), height = maxOf(44.dp, height))
            .drawBehind {
                val radius = width.toPx() * 1.325f * haloScale
                val haloCenter = Offset(size.width * 0.5f, size.height * 0.5f - height.toPx() * 0.22f)
                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(
                            colors.cottageGlow.copy(alpha = min(1f, baseAlpha)),
                            colors.fish.copy(alpha = min(0.54f, baseAlpha * 0.40f)),
                            colors.butterSoft.copy(alpha = min(0.58f, baseAlpha * 0.36f)),
                            Color.Transparent
                        ),
                        center = haloCenter,
                        radius = max(12f, radius)
                    ),
                    radius = max(12f, radius),
                    center = haloCenter
                )
            }
            .semantics {
                role = Role.Button
                contentDescription = lampDesc
            }
            .clickable {
                PeelHaptics.soft(context, 0.6f)
                onTapLamp()
            }
    ) {
        if (customLampAsset != null) {
            if (mushroomBmp != null) {
                Canvas(modifier = Modifier.size(width = width, height = height)) {
                    val dstW = size.width.roundToInt()
                    val dstH = size.height.roundToInt()
                    clipRect(left = 0f, top = size.height * 0.57f, right = size.width, bottom = size.height) {
                        drawImage(
                            image = mushroomBmp,
                            dstOffset = IntOffset.Zero,
                            dstSize = IntSize(dstW, dstH)
                        )
                    }
                }
            }
            StickerArtwork(
                assetKey = customLampAsset,
                size = width * 1.12f,
                strippedWhiteBorder = true,
                modifier = Modifier.offset(y = -height * 0.12f)
            )
        } else if (mushroomBmp != null) {
            Image(
                bitmap = mushroomBmp,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier.size(width = width, height = height)
            )
        }
    }
}

@Composable
private fun VisitingFriendView(
    friend: FriendRecord,
    size: Dp,
    animationsEnabled: Boolean,
    onTap: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val stage = PenguinLeveling.stage(friend.penguin.level)
    var waveTimeSec by remember { mutableDoubleStateOf(0.25) }

    LaunchedEffect(animationsEnabled) {
        if (!animationsEnabled) return@LaunchedEffect
        var lastNanos = 0L
        while (isActive) {
            withFrameNanos { nanos ->
                if (lastNanos != 0L) {
                    waveTimeSec += ((nanos - lastNanos) / 1_000_000_000.0).coerceIn(0.0, 0.05)
                }
                lastNanos = nanos
            }
        }
    }

    val pose = remember(waveTimeSec, animationsEnabled) {
        if (animationsEnabled) {
            SkeletonClipEvaluator.evaluate(PenguinAnimState.WAVING, waveTimeSec)
        } else {
            SkeletonClipEvaluator.staticPose(PenguinAnimState.WAVING)
        }
    }
    val desc = "${friend.penguin.name}, ${L10n.text("cottage.visitingBadge", lang)}"

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
        modifier = modifier
            .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
            .semantics {
                role = Role.Button
                contentDescription = desc
            }
            .clickable {
                PeelHaptics.soft(context, 0.6f)
                onTap()
            }
    ) {
        PenguinRigView(
            pose = pose,
            state = PenguinAnimState.WAVING,
            outfitSlots = friend.penguin.outfit,
            stage = stage,
            size = size,
            turnScaleX = -1f,
            showGroundShadow = true
        )
        Box(
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.paperCream.copy(alpha = 0.92f))
                .border(0.8.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                .padding(horizontal = 8.dp, vertical = 2.dp)
        ) {
            Text(
                text = friend.penguin.name,
                style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun PipCenterpieceLayer(
    penguinState: PenguinState,
    fullnessTier: PenguinFullnessTier,
    isPreviewStage: Boolean,
    hasVisitingFriend: Boolean,
    animationsEnabled: Boolean,
    overrideAnimState: PenguinAnimState?,
    roomWidth: Dp,
    pipSize: Dp,
    timeTick: Int,
    onTapAdventurePenguin: () -> Unit,
    onTapPenguin: () -> Unit,
    onPetPenguinTick: () -> Unit,
    onDropPenguin: () -> Unit,
    modifier: Modifier = Modifier
) {
    val activeAdventure: PenguinAdventureState? = if (!isPreviewStage) {
        penguinState.adventure?.takeIf { !it.claimed }
    } else {
        null
    }

    if (activeAdventure != null) {
        AdventurePipLayer(
            penguinState = penguinState,
            adventure = activeAdventure,
            pipSize = pipSize,
            animationsEnabled = animationsEnabled,
            timeTick = timeTick,
            onTapAdventurePenguin = onTapAdventurePenguin,
            modifier = modifier
        )
    } else {
        val tierWanderScale = when (fullnessTier) {
            PenguinFullnessTier.HUNGRY -> 0f
            PenguinFullnessTier.PECKISH -> 0.55f
            PenguinFullnessTier.COZY -> 1.0f
            PenguinFullnessTier.ENERGIZED -> 1.18f
        }
        val baseWander = if (hasVisitingFriend) {
            minOf(34.dp, roomWidth * 0.085f)
        } else {
            minOf(if (isPreviewStage) 26.dp else 56.dp, roomWidth * 0.14f)
        }
        val maxWander = baseWander * tierWanderScale
        val resolvedBaseState = overrideAnimState ?: if (isPreviewStage) {
            PenguinAnimState.IDLE
        } else {
            when (PenguinCare.effectiveMood(penguinState)) {
                PenguinMood.HUNGRY -> PenguinAnimState.HUNGRY_PLEAD
                PenguinMood.SLEEPY -> PenguinAnimState.SLEEPY_NOD
                else -> PenguinAnimState.IDLE
            }
        }
        val flight = LocalFlightController.current

        Box(contentAlignment = Alignment.Center, modifier = modifier) {
            InteractivePenguinView(
                penguinState = penguinState,
                baseState = resolvedBaseState,
                fullnessTierOverride = fullnessTier,
                size = pipSize,
                animated = animationsEnabled,
                allowDrag = !isPreviewStage && animationsEnabled,
                allowWander = !isPreviewStage && overrideAnimState == null && animationsEnabled,
                wanderRange = maxWander,
                speechBubble = null,
                showGroundShadow = true,
                onTap = onTapPenguin,
                onPetTick = if (isPreviewStage) null else onPetPenguinTick,
                onDrop = if (isPreviewStage) null else onDropPenguin
            )
            if (!isPreviewStage) {
                Box(
                    modifier = Modifier
                        .size(22.dp)
                        .offset(y = -pipSize * 0.14f)
                        .flightAnchor(FlightAnchorID.PENGUIN_MOUTH, flight)
                )
            }
        }
    }
}

@Composable
private fun AdventurePipLayer(
    penguinState: PenguinState,
    adventure: PenguinAdventureState,
    pipSize: Dp,
    animationsEnabled: Boolean,
    @Suppress("UNUSED_PARAMETER") timeTick: Int,
    onTapAdventurePenguin: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val flight = LocalFlightController.current
    val ready = AdventureEngine.isReadyToClaim(adventure, System.currentTimeMillis())

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier
            .flightAnchor(FlightAnchorID.PENGUIN_MOUTH, flight)
            .clickable {
                PeelHaptics.soft(context, 0.65f)
                onTapAdventurePenguin()
            }
    ) {
        PenguinAvatar(
            penguinState = penguinState,
            state = if (ready) PenguinAnimState.HAPPY_BOUNCE else PenguinAnimState.WALKING,
            size = pipSize * 0.86f,
            animated = animationsEnabled,
            modifier = Modifier.graphicsLayer { alpha = if (ready) 1f else 0.82f }
        )
        Box(
            modifier = Modifier
                .clip(CircleShape)
                .background(colors.paperCream.copy(alpha = 0.94f))
                .border(0.9.dp, colors.stitchLine.copy(alpha = 0.7f), CircleShape)
                .padding(horizontal = 10.dp, vertical = 4.dp)
        ) {
            Text(
                text = L10n.text(if (ready) "world.map.ready" else "world.map.activeTitle", lang),
                style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun CottageFloatingFeedbackPill(
    text: String,
    isGolden: Boolean,
    isInteractiveFeedNudge: Boolean,
    onClick: (() -> Unit)?,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val bgColor = (if (isGolden) colors.butterSoft else colors.paperCream).copy(alpha = 0.96f)
    val borderColor = if (isGolden) colors.fish.copy(alpha = 0.75f) else colors.lavender.copy(alpha = 0.75f)
    val clickableMod = if (isInteractiveFeedNudge && onClick != null) {
        Modifier
            .defaultMinSize(minHeight = 36.dp)
            .clickable {
                PeelHaptics.soft(context)
                onClick()
            }
    } else {
        Modifier
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        modifier = modifier
            .shadow(4.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(CircleShape)
            .background(bgColor)
            .border(BorderStroke(1.1.dp, borderColor), CircleShape)
            .then(clickableMod)
            .padding(horizontal = 12.dp, vertical = 6.dp)
    ) {
        Text(
            text = text,
            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        if (isInteractiveFeedNudge && onClick != null) {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = colors.coral,
                modifier = Modifier.size(15.dp)
            )
        }
    }
}

@Composable
private fun NocturnalCabinLightOverlay(
    width: Dp,
    height: Dp,
    usableTop: Dp,
    sceneH: Dp
) {
    val colors = Palette.current
    Canvas(modifier = Modifier.size(width = width, height = height)) {
        val w = size.width
        val h = max(1f, size.height)
        val winCy = ((usableTop + sceneH * 0.41f).toPx() / h).coerceIn(0.15f, 0.85f) * h
        val lampCy = ((usableTop + sceneH * 0.64f).toPx() / h).coerceIn(0.25f, 0.92f) * h

        drawRect(
            brush = Brush.radialGradient(
                colors = listOf(
                    colors.polar.copy(alpha = 0.20f),
                    colors.lavender.copy(alpha = 0.10f),
                    Color.Transparent
                ),
                center = Offset(w * 0.265f, winCy),
                radius = max(16f, w * 0.44f)
            ),
            blendMode = BlendMode.Screen
        )
        drawRect(
            brush = Brush.radialGradient(
                colors = listOf(
                    colors.cottageGlow.copy(alpha = 0.28f),
                    colors.fish.copy(alpha = 0.12f),
                    Color.Transparent
                ),
                center = Offset(w * 0.14f, lampCy),
                radius = max(16f, w * 0.48f)
            ),
            blendMode = BlendMode.Screen
        )
        drawRect(
            brush = Brush.radialGradient(
                colors = listOf(
                    Color.Transparent,
                    Color(0xFF0F0D17).copy(alpha = 0.32f)
                ),
                center = Offset(w * 0.46f, h * 0.62f),
                radius = max(32f, max(w, h) * 0.78f)
            )
        )
    }
}
