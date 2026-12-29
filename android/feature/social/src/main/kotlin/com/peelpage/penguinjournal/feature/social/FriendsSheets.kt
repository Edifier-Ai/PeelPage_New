package com.peelpage.penguinjournal.feature.social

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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Security
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.supabase.FriendRecord
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigView
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.PenguinRoomLayout
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonClipEvaluator
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import kotlinx.coroutines.launch

@Composable
fun FriendsPrivacyInfoSheet(
    languageCode: String,
    onDismiss: () -> Unit
) {
    SocialModalSheetScaffold(
        title = L10n.text("social.friends.title", languageCode),
        closeLabel = L10n.text("common.close", languageCode),
        onDismiss = onDismiss
    ) {
        FriendsPrivacyCardContent(languageCode = languageCode)
        Spacer(modifier = Modifier.height(12.dp))
    }
}

@Composable
private fun FriendsPrivacyCardContent(languageCode: String) {
    val colors = Palette.current
    DeckledPaperCard(
        seed = 31,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(18.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.Security,
                    contentDescription = null,
                    tint = colors.waxSage,
                    modifier = Modifier.size(20.dp)
                )
                Text(
                    text = L10n.text("social.friends.privacyNote", languageCode),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )
            }
            Text(
                text = L10n.text("android.social.friends.privacySheetBody", languageCode),
                style = PeelTypography.body(sizeSp = 14.5f),
                color = colors.inkSecondary
            )
        }
    }
}

@Composable
fun FriendCottageVisitSheet(
    friend: FriendRecord,
    hostPenguinState: PenguinState,
    languageCode: String,
    onDismiss: () -> Unit
) {
    SocialModalSheetScaffold(
        title = L10n.text("social.friends.visitTitle", languageCode),
        closeLabel = L10n.text("common.close", languageCode),
        onDismiss = onDismiss
    ) {
        FriendCottageVisitCard(friend = friend, hostPenguinState = hostPenguinState)
        Spacer(modifier = Modifier.height(16.dp))
    }
}

@Composable
private fun FriendCottageVisitCard(
    friend: FriendRecord,
    hostPenguinState: PenguinState
) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 6.dp)
    ) {
        DeckledPaperCard(
            seed = 79,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 20.dp, start = 16.dp, end = 16.dp, bottom = 18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                MiniatureCottagePreview(
                    friend = friend,
                    hostPenguinState = hostPenguinState,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(242.dp)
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
            modifier = Modifier.offset(y = (-7).dp)
        )
    }
}

@Composable
private fun MiniatureCottagePreview(
    friend: FriendRecord,
    hostPenguinState: PenguinState,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val room = friend.penguin.room
    val shape = RoundedCornerShape(22.dp)
    val friendStage = remember(friend.penguin.level) { PenguinLeveling.stage(friend.penguin.level) }
    val wavingPose = remember { SkeletonClipEvaluator.staticPose(PenguinAnimState.WAVING) }

    val wallKey = resolveWallAssetKey(room)
    val floorKey = resolveFloorAssetKey(room)
    val windowKey = if (room.window == "decor_window_porthole") "scene_window_porthole" else "scene_window_arch"
    val rugKey = resolveDecorAssetKey(room.slots["rug"], "scene_rug_sage")
    val deskKey = resolveDecorAssetKey(room.slots["desk"], "scene_desk_journal")
    val shelfKey = resolveDecorAssetKey(room.slots["shelf"], "scene_wall_shelf")
    val lampKey = resolveDecorAssetKey(room.slots["lamp"], "scene_lamp_mushroom")
    val plantKey = resolveOptionalDecorAssetKey(room.slots["plant"])
    val keepsakeKey = resolveOptionalDecorAssetKey(room.slots["keepsake"])

    val wallBmp = remember(context, wallKey) { AssetBitmapCache.load(context, wallKey) }
    val floorBmp = remember(context, floorKey) { AssetBitmapCache.load(context, floorKey) }

    BoxWithConstraints(
        modifier = modifier
            .clip(shape)
            .background(if (room.wallpaper == "decor_wallpaper_aurora") Color(0xFF1E243B) else colors.woodWarm)
            .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.65f)), shape)
    ) {
        val sceneW = maxWidth
        val sceneH = maxHeight

        if (wallBmp != null) {
            Image(
                bitmap = wallBmp,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        }

        if (floorBmp != null) {
            Image(
                bitmap = floorBmp,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(sceneH * 0.35f)
                    .align(Alignment.BottomCenter)
            )
        }

        MiniatureWindowAndLampGlow(
            isAurora = room.wallpaper == "decor_wallpaper_aurora" || colors.isDark,
            modifier = Modifier.fillMaxSize()
        )

        MiniatureSceneProp(
            assetKey = windowKey,
            size = 76.dp,
            xOffset = sceneW * 0.36f - 38.dp,
            yOffset = sceneH * 0.16f
        )

        MiniatureSceneProp(
            assetKey = "scene_door_mailbox",
            size = 86.dp,
            xOffset = sceneW * 0.88f - 43.dp,
            yOffset = sceneH * 0.28f
        )

        MiniatureSceneProp(
            assetKey = shelfKey,
            size = 54.dp,
            xOffset = sceneW * 0.65f - 27.dp,
            yOffset = sceneH * 0.24f,
            stripped = shelfKey.startsWith("stk_")
        )

        MiniatureSceneProp(
            assetKey = deskKey,
            size = 72.dp,
            xOffset = sceneW * 0.65f - 36.dp,
            yOffset = sceneH * 0.45f,
            stripped = deskKey.startsWith("stk_")
        )

        if (plantKey != null) {
            MiniatureSceneProp(
                assetKey = plantKey,
                size = 46.dp,
                xOffset = sceneW * 0.26f - 23.dp,
                yOffset = sceneH * 0.48f,
                stripped = true
            )
        }

        if (keepsakeKey != null) {
            MiniatureSceneProp(
                assetKey = keepsakeKey,
                size = 38.dp,
                xOffset = sceneW * 0.78f - 19.dp,
                yOffset = sceneH * 0.52f,
                stripped = true
            )
        }

        MiniatureSceneProp(
            assetKey = rugKey,
            size = 112.dp,
            xOffset = sceneW * 0.46f - 56.dp,
            yOffset = sceneH * 0.62f,
            stripped = rugKey.startsWith("stk_")
        )

        MiniatureSceneProp(
            assetKey = lampKey,
            size = 64.dp,
            xOffset = sceneW * 0.12f - 32.dp,
            yOffset = sceneH * 0.48f,
            stripped = lampKey.startsWith("stk_")
        )

        InteractivePenguinView(
            penguinState = hostPenguinState,
            size = 96.dp,
            allowDrag = false,
            allowWander = false,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .offset(x = (-22).dp, y = (-16).dp)
        )

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(3.dp),
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(end = 20.dp, bottom = 12.dp)
        ) {
            PenguinRigView(
                pose = wavingPose,
                state = PenguinAnimState.WAVING,
                outfitSlots = friend.penguin.outfit,
                stage = friendStage,
                size = 78.dp,
                turnScaleX = -1f,
                showGroundShadow = true
            )
            Surface(
                shape = CircleShape,
                color = colors.paperCream.copy(alpha = 0.92f),
                border = BorderStroke(0.8.dp, colors.stitchLine.copy(alpha = 0.6f))
            ) {
                Text(
                    text = friend.penguin.name,
                    style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.5.dp)
                )
            }
        }
    }
}

@Composable
private fun MiniatureWindowAndLampGlow(
    isAurora: Boolean,
    modifier: Modifier = Modifier
) {
    val lampColor = Palette.current.cottageGlow
    val skyColor = if (isAurora) Color(0xFF7DE2D1) else Color(0xFFFFF0C2)
    Canvas(modifier = modifier) {
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(skyColor.copy(alpha = 0.34f), Color.Transparent),
                center = Offset(size.width * 0.36f, size.height * 0.32f),
                radius = size.minDimension * 0.36f
            ),
            radius = size.minDimension * 0.36f,
            center = Offset(size.width * 0.36f, size.height * 0.32f)
        )
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(lampColor.copy(alpha = 0.42f), Color.Transparent),
                center = Offset(size.width * 0.14f, size.height * 0.62f),
                radius = size.minDimension * 0.32f
            ),
            radius = size.minDimension * 0.32f,
            center = Offset(size.width * 0.14f, size.height * 0.62f)
        )
    }
}

@Composable
private fun MiniatureSceneProp(
    assetKey: String,
    size: Dp,
    xOffset: Dp,
    yOffset: Dp,
    stripped: Boolean = false
) {
    StickerArtwork(
        assetKey = assetKey,
        size = size,
        strippedWhiteBorder = stripped,
        modifier = Modifier.offset(x = xOffset, y = yOffset)
    )
}

private fun resolveWallAssetKey(room: PenguinRoomLayout): String = when (room.wallpaper) {
    "decor_wallpaper_aurora" -> "scene_wall_aurora"
    "decor_wallpaper_cozy_wood" -> "scene_wall_cozy_wood"
    "decor_wallpaper_sage" -> "scene_wall_sage"
    else -> "scene_wall_wood"
}

private fun resolveFloorAssetKey(room: PenguinRoomLayout): String = when (room.floor) {
    "decor_floor_ice" -> "scene_floor_ice"
    "decor_floor_terracotta" -> "scene_floor_terracotta"
    else -> "scene_floor_oak"
}

private fun resolveDecorAssetKey(rawId: String?, defaultSceneKey: String): String =
    resolveOptionalDecorAssetKey(rawId) ?: defaultSceneKey

private fun resolveOptionalDecorAssetKey(rawId: String?): String? {
    if (rawId.isNullOrBlank()) return null
    val gachaMatch = GachaEngine.defaultPool.firstOrNull { it.id == rawId || it.canonicalId == rawId }
    if (gachaMatch != null) return gachaMatch.assetKey
    return if (rawId.startsWith("stk_") || rawId.startsWith("scene_")) rawId else "stk_$rawId"
}

@Composable
fun FriendGiftPackSheet(
    friend: FriendRecord,
    appState: PeelAppState,
    repository: FriendsSocialRepository,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()

    var sendingPackId by remember { mutableStateOf<String?>(null) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    val availablePacks = remember(appState.catalogPacks) {
        appState.catalogPacks.filter { it.isAvailable }
    }

    fun sendGift(pack: StickerPack) {
        errorMessage = null
        sendingPackId = pack.id
        scope.launch {
            val ok = repository.giftStickerPack(friend, pack, appState.isPro)
            sendingPackId = null
            if (ok) {
                PeelHaptics.celebrate(context)
                callbacks.onShowToast(
                    L10n.format("social.gift.sent", lang, friend.penguin.name),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
                onDismiss()
            } else {
                PeelHaptics.soft(context)
                errorMessage = L10n.text("shop.offline", lang)
            }
        }
    }

    SocialModalSheetScaffold(
        title = L10n.text("social.gift.title", lang),
        closeLabel = L10n.text("common.close", lang),
        onDismiss = onDismiss
    ) {
        FriendGiftPackSheetBody(
            friendName = friend.penguin.name,
            packs = availablePacks,
            isPro = appState.isPro,
            fishBalance = appState.fishBalance,
            languageCode = lang,
            isBusy = sendingPackId != null,
            errorMessage = errorMessage,
            onRequirePro = {
                PeelHaptics.soft(context)
                callbacks.onOpenPaywall()
            },
            onInsufficientFish = {
                PeelHaptics.soft(context)
                errorMessage = L10n.text("social.gift.insufficientFish", lang)
            },
            onSendGift = ::sendGift
        )
    }
}

@Composable
private fun FriendGiftPackSheetBody(
    friendName: String,
    packs: List<StickerPack>,
    isPro: Boolean,
    fishBalance: Int,
    languageCode: String,
    isBusy: Boolean,
    errorMessage: String?,
    onRequirePro: () -> Unit,
    onInsufficientFish: () -> Unit,
    onSendGift: (StickerPack) -> Unit
) {
    val colors = Palette.current
    Column(
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(bottom = 20.dp)
    ) {
        Text(
            text = L10n.format("social.gift.subtitle", languageCode, friendName),
            style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Medium),
            color = colors.inkSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )

        if (!errorMessage.isNullOrBlank()) {
            GiftErrorBanner(message = errorMessage)
        }

        packs.forEachIndexed { index, pack ->
            FriendGiftPackRow(
                pack = pack,
                index = index,
                isPro = isPro,
                fishBalance = fishBalance,
                languageCode = languageCode,
                isBusy = isBusy,
                onRequirePro = onRequirePro,
                onInsufficientFish = onInsufficientFish,
                onSendGift = { onSendGift(pack) }
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SocialModalSheetScaffold(
    title: String,
    closeLabel: String,
    onDismiss: () -> Unit,
    content: @Composable () -> Unit
) {
    val colors = Palette.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas
    ) {
        Box(modifier = Modifier.fillMaxWidth()) {
            PaperGrainOverlay(opacity = 0.055f, modifier = Modifier.matchParentSize())
            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp, vertical = 8.dp)
            ) {
                SocialSheetHeader(
                    title = title,
                    closeLabel = closeLabel,
                    onClose = onDismiss
                )
                content()
            }
        }
    }
}

@Composable
private fun GiftErrorBanner(message: String) {
    val colors = Palette.current
    val shape = RoundedCornerShape(12.dp)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.coral.copy(alpha = 0.12f))
            .border(1.dp, colors.coral.copy(alpha = 0.45f), shape)
            .padding(horizontal = 12.dp, vertical = 10.dp)
    ) {
        Icon(
            imageVector = Icons.Default.Warning,
            contentDescription = null,
            tint = colors.coral,
            modifier = Modifier.size(16.dp)
        )
        Text(
            text = message,
            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
            color = colors.coral
        )
    }
}

@Composable
private fun FriendGiftPackRow(
    pack: StickerPack,
    index: Int,
    isPro: Boolean,
    fishBalance: Int,
    languageCode: String,
    isBusy: Boolean,
    onRequirePro: () -> Unit,
    onInsufficientFish: () -> Unit,
    onSendGift: () -> Unit
) {
    val colors = Palette.current
    val price = if (isPro) pack.proPriceFish else pack.regularPriceFish
    val proBlocked = pack.isProExclusive && !isPro
    val canAfford = fishBalance >= price
    val canSend = !proBlocked && canAfford && !isBusy

    val buttonLabel = when {
        proBlocked -> L10n.text("social.gift.proRequired", languageCode)
        !canAfford -> L10n.text("social.gift.insufficientFish", languageCode)
        price == 0 -> L10n.text("social.gift.free", languageCode)
        else -> L10n.format("social.gift.send", languageCode, price)
    }

    val coverKey = pack.items.firstOrNull()?.itemKey ?: pack.coverAssetKey
    val coverUrl = pack.items.firstOrNull()?.resolvedRemoteUrl ?: pack.coverImageUrl?.takeIf { it.isNotBlank() }

    DeckledPaperCard(
        seed = index * 13 + 17,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            if (coverKey.isNotBlank()) {
                StickerArtwork(
                    assetKey = coverKey,
                    remoteUrl = coverUrl,
                    size = 52.dp
                )
            }

            Text(
                text = pack.title(languageCode),
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )

            StitchedPillButton(
                text = buttonLabel,
                role = if (canSend) StitchedPillRole.PRIMARY else StitchedPillRole.CREAM,
                compact = true,
                enabled = !isBusy,
                trailingSticker = if (!proBlocked && canAfford && price > 0) {
                    UIStickerAsset.BADGE_FISH_COIN.key
                } else {
                    null
                },
                onClick = {
                    when {
                        proBlocked -> onRequirePro()
                        !canAfford -> onInsufficientFish()
                        else -> onSendGift()
                    }
                }
            )
        }
    }
}

@Composable
internal fun SocialSheetHeader(
    title: String,
    closeLabel: String,
    onClose: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
        modifier = modifier.fillMaxWidth()
    ) {
        Text(
            text = title,
            style = PeelTypography.pageTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        Surface(
            shape = CircleShape,
            color = colors.paperCream.copy(alpha = 0.96f),
            border = BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)),
            shadowElevation = 2.dp,
            modifier = Modifier
                .defaultMinSize(minWidth = 44.dp, minHeight = 36.dp)
                .clip(CircleShape)
                .clickable {
                    PeelHaptics.soft(context)
                    onClose()
                }
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp)
            ) {
                Text(
                    text = closeLabel,
                    style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1
                )
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = closeLabel,
                    tint = colors.ink,
                    modifier = Modifier.size(14.dp)
                )
            }
        }
    }
}
