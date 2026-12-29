package com.peelpage.penguinjournal.feature.social

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Security
import androidx.compose.material.icons.filled.WavingHand
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.supabase.FriendRecord
import com.peelpage.penguinjournal.core.data.supabase.FriendRequestRecord
import com.peelpage.penguinjournal.core.data.supabase.FriendsSnapshot
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigView
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinGrowthStage
import com.peelpage.penguinjournal.core.domain.penguin.PenguinLeveling
import com.peelpage.penguinjournal.core.domain.penguin.SkeletonClipEvaluator
import kotlinx.coroutines.launch
import kotlin.math.max

@Composable
fun FriendsTabContent(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()

    val repository = remember(appStore) { FriendsSocialRepository(appStore) }
    var liveSnapshot by remember(appState.friendsSnapshot) { mutableStateOf(appState.friendsSnapshot) }
    var codeInput by remember { mutableStateOf("") }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var showPrivacySheet by remember { mutableStateOf(false) }
    var visitingFriend by remember { mutableStateOf<FriendRecord?>(null) }
    var giftingFriend by remember { mutableStateOf<FriendRecord?>(null) }

    LaunchedEffect(appState.friendsSnapshot.isRemoteConfigured, lang) {
        if (appState.friendsSnapshot.isRemoteConfigured && appStore.remoteClient.isConfigured) {
            liveSnapshot = repository.refresh(liveSnapshot)
        }
    }

    fun submitAddFriend() {
        errorMessage = null
        scope.launch {
            val updated = repository.sendRequest(codeInput, liveSnapshot)
            if (updated != null) {
                liveSnapshot = updated
                codeInput = ""
                PeelHaptics.celebrate(context)
            } else {
                PeelHaptics.soft(context)
                errorMessage = L10n.text("shop.offline", lang)
            }
        }
    }

    fun respondIncoming(req: FriendRequestRecord, accept: Boolean) {
        scope.launch {
            val updated = repository.respondToRequest(req, accept, liveSnapshot)
            if (updated != null) {
                liveSnapshot = updated
            } else {
                errorMessage = L10n.text("shop.offline", lang)
            }
        }
    }

    fun greetFriend(friend: FriendRecord) {
        scope.launch {
            val res = repository.greetFriend(friend, liveSnapshot)
            if (res != null) {
                liveSnapshot = res.second
                PeelHaptics.celebrate(context)
                callbacks.onShowToast(
                    L10n.format("social.friends.greetSuccess", lang, res.first),
                    UIStickerAsset.BADGE_FISH_COIN.key,
                    null,
                    null
                )
            } else {
                errorMessage = L10n.text("shop.offline", lang)
            }
        }
    }

    fun removeById(targetId: String) {
        scope.launch {
            val updated = repository.removeFriendOrRequest(targetId, liveSnapshot)
            if (updated != null) liveSnapshot = updated
        }
    }

    fun blockById(friendId: String) {
        scope.launch {
            val updated = repository.blockFriend(friendId, liveSnapshot)
            if (updated != null) liveSnapshot = updated
        }
    }

    fun reportById(friendId: String) {
        scope.launch {
            val ok = repository.reportFriend(friendId)
            if (ok) {
                callbacks.onShowToast(L10n.text("social.friends.reported", lang), null, null, null)
            } else {
                errorMessage = L10n.text("shop.offline", lang)
            }
        }
    }

    fun cancelOutgoing(req: FriendRequestRecord) {
        removeById(req.requestId.ifBlank { req.userId })
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas)
    ) {
        PaperGrainOverlay(opacity = 0.055f, seed = 0x46524E44L, modifier = Modifier.matchParentSize())

        Column(
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(20.dp)
        ) {
            MyFriendCodeCard(
                displayCode = appState.profile.displayCode,
                outfitSlots = appState.penguinState.outfit,
                stage = appState.levelProgress.stage,
                languageCode = lang,
                onCopy = {
                    copyTextToClipboard(context, appState.profile.displayCode)
                    PeelHaptics.soft(context)
                    callbacks.onShowToast(L10n.text("social.friends.copied", lang), null, null, null)
                }
            )

            PrivacyProtectionPill(
                languageCode = lang,
                onClick = {
                    PeelHaptics.soft(context)
                    showPrivacySheet = true
                }
            )

            if (!appState.friendsSnapshot.isRemoteConfigured) {
                FriendsOfflineCard(languageCode = lang)
            } else {
                AddFriendCard(
                    codeInput = codeInput,
                    onCodeChange = { codeInput = it.uppercase().take(16) },
                    greetingsSentToday = liveSnapshot.greetingsSentToday,
                    maxGreetingsPerDay = liveSnapshot.maxGreetingsPerDay,
                    languageCode = lang,
                    onSubmit = ::submitAddFriend
                )

                if (!errorMessage.isNullOrBlank()) {
                    Text(
                        text = errorMessage.orEmpty(),
                        style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
                        color = colors.coral,
                        modifier = Modifier.padding(horizontal = 4.dp)
                    )
                }

                if (liveSnapshot.incomingRequests.isNotEmpty()) {
                    IncomingRequestsSection(
                        requests = liveSnapshot.incomingRequests,
                        languageCode = lang,
                        onRespond = ::respondIncoming
                    )
                }

                FriendsListSection(
                    snapshot = liveSnapshot,
                    languageCode = lang,
                    onGreet = ::greetFriend,
                    onVisit = { friend ->
                        PeelHaptics.soft(context)
                        visitingFriend = friend
                    },
                    onGift = { friend ->
                        PeelHaptics.soft(context)
                        giftingFriend = friend
                    },
                    onRemove = { removeById(it.userId) },
                    onBlock = { blockById(it.userId) },
                    onReport = { reportById(it.userId) }
                )

                if (liveSnapshot.outgoingRequests.isNotEmpty()) {
                    OutgoingRequestsSection(
                        requests = liveSnapshot.outgoingRequests,
                        languageCode = lang,
                        onCancel = ::cancelOutgoing
                    )
                }
            }
        }
    }

    if (showPrivacySheet) {
        FriendsPrivacyInfoSheet(
            languageCode = lang,
            onDismiss = { showPrivacySheet = false }
        )
    }

    val activeVisiting = visitingFriend
    if (activeVisiting != null) {
        FriendCottageVisitSheet(
            friend = activeVisiting,
            hostPenguinState = appState.penguinState,
            languageCode = lang,
            onDismiss = { visitingFriend = null }
        )
    }

    val activeGifting = giftingFriend
    if (activeGifting != null) {
        FriendGiftPackSheet(
            friend = activeGifting,
            appState = appState,
            repository = repository,
            callbacks = callbacks,
            onDismiss = { giftingFriend = null }
        )
    }
}

@Composable
private fun MyFriendCodeCard(
    displayCode: String,
    outfitSlots: Map<String, String>,
    stage: PenguinGrowthStage,
    languageCode: String,
    onCopy: () -> Unit
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 11,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 20.dp, start = 16.dp, end = 16.dp, bottom = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                FriendPenguinBadge(
                    outfitSlots = outfitSlots,
                    stage = stage,
                    size = 54.dp
                )

                Column(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = L10n.text("social.friends.myCode", languageCode),
                        style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                        color = colors.inkSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = displayCode,
                        style = TextStyle(
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Bold,
                            fontSize = 19.sp
                        ),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                StitchedPillButton(
                    text = L10n.text("social.friends.copyCode", languageCode),
                    onClick = onCopy,
                    role = StitchedPillRole.CREAM,
                    compact = true
                )
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.LAVENDER,
            width = 88.dp,
            height = 18.dp,
            rotationDegrees = -1.4f,
            modifier = Modifier.offset(y = (-7).dp)
        )
    }
}

@Composable
private fun PrivacyProtectionPill(
    languageCode: String,
    onClick: () -> Unit
) {
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 40.dp)
            .clip(CircleShape)
            .background(colors.sageSoft.copy(alpha = 0.62f))
            .border(0.9.dp, colors.waxSage.copy(alpha = 0.45f), CircleShape)
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp)
    ) {
        Icon(
            imageVector = Icons.Default.Security,
            contentDescription = null,
            tint = colors.waxSage,
            modifier = Modifier.size(16.dp)
        )
        Text(
            text = L10n.text("social.friends.privacyNote", languageCode),
            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
            color = colors.inkSecondary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Icon(
            imageVector = Icons.Outlined.Info,
            contentDescription = null,
            tint = colors.inkSecondary,
            modifier = Modifier.size(16.dp)
        )
    }
}

@Composable
private fun FriendsOfflineCard(languageCode: String) {
    val colors = Palette.current

    DeckledPaperCard(
        seed = 19,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(horizontal = 20.dp, vertical = 22.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            StickerImageView(asset = UIStickerAsset.PENGUIN_IDLE, size = 68.dp)
            Text(
                text = L10n.text("social.friends.offlineTitle", languageCode),
                style = PeelTypography.cardTitle,
                color = colors.ink,
                textAlign = TextAlign.Center
            )
            Text(
                text = L10n.text("social.friends.offlineBody", languageCode),
                style = PeelTypography.body(sizeSp = 13.5f),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun AddFriendCard(
    codeInput: String,
    onCodeChange: (String) -> Unit,
    greetingsSentToday: Int,
    maxGreetingsPerDay: Int,
    languageCode: String,
    onSubmit: () -> Unit
) {
    val colors = Palette.current
    val inputShape = RoundedCornerShape(12.dp)

    DeckledPaperCard(
        seed = 29,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(16.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier
                        .weight(1f)
                        .defaultMinSize(minHeight = 44.dp)
                        .clip(inputShape)
                        .background(colors.canvas)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), inputShape)
                        .padding(horizontal = 12.dp)
                ) {
                    if (codeInput.isEmpty()) {
                        Text(
                            text = L10n.text("social.friends.addPlaceholder", languageCode),
                            style = PeelTypography.body(sizeSp = 13.5f),
                            color = colors.inkTertiary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    BasicTextField(
                        value = codeInput,
                        onValueChange = onCodeChange,
                        singleLine = true,
                        cursorBrush = SolidColor(colors.lavender),
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.Characters,
                            autoCorrectEnabled = false
                        ),
                        textStyle = TextStyle(
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Medium,
                            fontSize = 15.sp,
                            color = colors.ink
                        ),
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                StitchedPillButton(
                    text = L10n.text("social.friends.addButton", languageCode),
                    onClick = onSubmit,
                    role = StitchedPillRole.PRIMARY,
                    compact = true,
                    enabled = codeInput.trim().isNotEmpty()
                )
            }

            Text(
                text = L10n.format(
                    "social.friends.greetLimit",
                    languageCode,
                    greetingsSentToday,
                    maxGreetingsPerDay
                ),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Medium),
                color = colors.inkSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun IncomingRequestsSection(
    requests: List<FriendRequestRecord>,
    languageCode: String,
    onRespond: (FriendRequestRecord, Boolean) -> Unit
) {
    val colors = Palette.current

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            text = L10n.text("social.friends.incoming", languageCode),
            style = PeelTypography.sectionTitle,
            color = colors.ink
        )

        requests.forEach { req ->
            DeckledPaperCard(
                seed = 37,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(14.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    FriendPenguinBadge(size = 46.dp)
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = req.penguinName,
                            style = PeelTypography.cardTitle,
                            color = colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = req.displayCode,
                            style = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp),
                            color = colors.inkSecondary,
                            maxLines = 1
                        )
                    }
                    StitchedPillButton(
                        text = L10n.text("social.friends.accept", languageCode),
                        onClick = { onRespond(req, true) },
                        role = StitchedPillRole.PRIMARY,
                        compact = true
                    )
                    StitchedPillButton(
                        text = L10n.text("social.friends.decline", languageCode),
                        onClick = { onRespond(req, false) },
                        role = StitchedPillRole.CREAM,
                        compact = true
                    )
                }
            }
        }
    }
}

@Composable
private fun FriendsListSection(
    snapshot: FriendsSnapshot,
    languageCode: String,
    onGreet: (FriendRecord) -> Unit,
    onVisit: (FriendRecord) -> Unit,
    onGift: (FriendRecord) -> Unit,
    onRemove: (FriendRecord) -> Unit,
    onBlock: (FriendRecord) -> Unit,
    onReport: (FriendRecord) -> Unit
) {
    val colors = Palette.current

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            text = L10n.text("social.friends.list", languageCode),
            style = PeelTypography.sectionTitle,
            color = colors.ink
        )

        if (snapshot.friends.isEmpty()) {
            DeckledPaperCard(
                seed = 43,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(horizontal = 20.dp, vertical = 22.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    StickerImageView(asset = UIStickerAsset.PENGUIN_IDLE, size = 68.dp)
                    Text(
                        text = L10n.text("social.friends.empty", languageCode),
                        style = PeelTypography.body(sizeSp = 14.5f),
                        color = colors.inkSecondary,
                        textAlign = TextAlign.Center
                    )
                }
            }
        } else {
            snapshot.friends.forEachIndexed { idx, friend ->
                val canGreet = !friend.greetedToday &&
                    snapshot.greetingsSentToday < snapshot.maxGreetingsPerDay
                FriendItemCard(
                    friend = friend,
                    index = idx,
                    canGreet = canGreet,
                    languageCode = languageCode,
                    onGreet = { onGreet(friend) },
                    onVisit = { onVisit(friend) },
                    onGift = { onGift(friend) },
                    onRemove = { onRemove(friend) },
                    onBlock = { onBlock(friend) },
                    onReport = { onReport(friend) }
                )
            }
        }
    }
}

@Composable
private fun FriendItemCard(
    friend: FriendRecord,
    index: Int,
    canGreet: Boolean,
    languageCode: String,
    onGreet: () -> Unit,
    onVisit: () -> Unit,
    onGift: () -> Unit,
    onRemove: () -> Unit,
    onBlock: () -> Unit,
    onReport: () -> Unit
) {
    val colors = Palette.current
    val tapeStyles = remember {
        listOf(WashiTapeStyle.SAGE_GRID, WashiTapeStyle.CORAL, WashiTapeStyle.BUTTER)
    }
    val stage = remember(friend.penguin.level) { PenguinLeveling.stage(friend.penguin.level) }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = index * 19 + 51,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 18.dp, start = 14.dp, end = 14.dp, bottom = 14.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                FriendItemHeaderRow(
                    friend = friend,
                    stage = stage,
                    languageCode = languageCode,
                    onRemove = onRemove,
                    onBlock = onBlock,
                    onReport = onReport
                )

                FriendCompactActionRow(
                    greetedToday = friend.greetedToday,
                    canGreet = canGreet,
                    languageCode = languageCode,
                    onGreet = onGreet,
                    onVisit = onVisit,
                    onGift = onGift
                )
            }
        }

        WashiTapeStrip(
            style = tapeStyles[index % tapeStyles.size],
            width = 64.dp,
            height = 16.dp,
            rotationDegrees = if (index % 2 == 0) -1.8f else 1.8f,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = 18.dp, y = (-6).dp)
        )
    }
}

@Composable
private fun FriendItemHeaderRow(
    friend: FriendRecord,
    stage: PenguinGrowthStage,
    languageCode: String,
    onRemove: () -> Unit,
    onBlock: () -> Unit,
    onReport: () -> Unit
) {
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        FriendPenguinBadge(
            outfitSlots = friend.penguin.outfit,
            stage = stage,
            size = 54.dp
        )

        Column(
            verticalArrangement = Arrangement.spacedBy(3.dp),
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = friend.penguin.name,
                style = PeelTypography.cardTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = friend.displayCode,
                style = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.sp),
                color = colors.inkSecondary,
                maxLines = 1
            )
            if (friend.receivedGreetingToday) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.WavingHand,
                        contentDescription = null,
                        tint = colors.fish,
                        modifier = Modifier.size(13.dp)
                    )
                    Text(
                        text = L10n.text("social.friends.receivedGreeting", languageCode),
                        style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                        color = colors.fish,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }

        FriendOverflowMenuButton(
            languageCode = languageCode,
            onRemove = onRemove,
            onBlock = onBlock,
            onReport = onReport
        )
    }
}

@Composable
private fun FriendOverflowMenuButton(
    languageCode: String,
    onRemove: () -> Unit,
    onBlock: () -> Unit,
    onReport: () -> Unit
) {
    val colors = Palette.current
    var expanded by remember { mutableStateOf(false) }

    Box {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(44.dp)
                .clip(CircleShape)
                .clickable { expanded = true }
        ) {
            Icon(
                imageVector = Icons.Default.MoreHoriz,
                contentDescription = null,
                tint = colors.inkSecondary
            )
        }
        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false }
        ) {
            DropdownMenuItem(
                text = {
                    Text(text = L10n.text("social.friends.report", languageCode), color = colors.ink)
                },
                onClick = {
                    expanded = false
                    onReport()
                }
            )
            DropdownMenuItem(
                text = {
                    Text(text = L10n.text("social.friends.remove", languageCode), color = colors.coral)
                },
                onClick = {
                    expanded = false
                    onRemove()
                }
            )
            DropdownMenuItem(
                text = {
                    Text(text = L10n.text("social.friends.block", languageCode), color = colors.coral)
                },
                onClick = {
                    expanded = false
                    onBlock()
                }
            )
        }
    }
}

@Composable
private fun FriendCompactActionRow(
    greetedToday: Boolean,
    canGreet: Boolean,
    languageCode: String,
    onGreet: () -> Unit,
    onVisit: () -> Unit,
    onGift: () -> Unit
) {
    val colors = Palette.current
    val greetText = if (greetedToday) {
        L10n.text("social.friends.greeted", languageCode)
    } else {
        shortGreetVerb(L10n.text("social.friends.greet", languageCode))
    }

    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        CompactStitchedActionPill(
            role = if (canGreet) StitchedPillRole.PRIMARY else StitchedPillRole.CREAM,
            enabled = canGreet,
            onClick = onGreet,
            modifier = Modifier.weight(1f)
        ) {
            val fg = if (canGreet) colors.stickerWhite else colors.ink
            Text(
                text = greetText,
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                color = fg,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (!greetedToday) {
                StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 14.dp)
                Text(
                    text = "+5",
                    style = PeelTypography.fishDigits.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold),
                    color = fg,
                    maxLines = 1
                )
            }
        }

        CompactStitchedActionPill(
            role = StitchedPillRole.CREAM,
            enabled = true,
            onClick = onVisit,
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = L10n.text("social.friends.visit", languageCode),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        CompactStitchedActionPill(
            role = StitchedPillRole.CREAM,
            enabled = true,
            onClick = onGift,
            modifier = Modifier.weight(1f)
        ) {
            Text(
                text = L10n.text("social.friends.gift", languageCode),
                style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun CompactStitchedActionPill(
    role: StitchedPillRole,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit
) {
    val colors = Palette.current
    val bg = if (role == StitchedPillRole.PRIMARY) colors.buttonPrimary else colors.paperCream
    val stitchColor = if (role == StitchedPillRole.PRIMARY) {
        colors.stickerWhite.copy(alpha = 0.65f)
    } else {
        colors.stitchLine
    }
    val outerBorder = if (role == StitchedPillRole.CREAM) {
        colors.stitchLine.copy(alpha = 0.65f)
    } else {
        colors.ink.copy(alpha = 0.12f)
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .defaultMinSize(minHeight = 44.dp)
            .shadow(2.dp, CircleShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(CircleShape)
            .background(bg.copy(alpha = if (enabled || role == StitchedPillRole.CREAM) 1f else 0.55f))
            .border(0.8.dp, outerBorder, CircleShape)
            .drawWithContent {
                drawContent()
                val inset = 2.8.dp.toPx()
                val innerW = max(1f, size.width - inset * 2f)
                val innerH = max(1f, size.height - inset * 2f)
                drawRoundRect(
                    color = stitchColor,
                    topLeft = Offset(inset, inset),
                    size = Size(innerW, innerH),
                    cornerRadius = CornerRadius(innerH * 0.5f, innerH * 0.5f),
                    style = Stroke(
                        width = 1.dp.toPx(),
                        cap = StrokeCap.Round,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 2.8.dp.toPx()))
                    )
                )
            }
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 6.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            content()
        }
    }
}

@Composable
private fun OutgoingRequestsSection(
    requests: List<FriendRequestRecord>,
    languageCode: String,
    onCancel: (FriendRequestRecord) -> Unit
) {
    val colors = Palette.current

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            text = L10n.text("social.friends.outgoing", languageCode),
            style = PeelTypography.sectionTitle,
            color = colors.ink
        )

        requests.forEach { req ->
            DeckledPaperCard(
                seed = 67,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(14.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    FriendPenguinBadge(size = 42.dp)
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = req.penguinName,
                            style = PeelTypography.cardTitle,
                            color = colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "${req.displayCode} • ${L10n.text("social.friends.pendingLabel", languageCode)}",
                            style = PeelTypography.body(sizeSp = 12.5f),
                            color = colors.inkSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    StitchedPillButton(
                        text = L10n.text("social.friends.remove", languageCode),
                        onClick = { onCancel(req) },
                        role = StitchedPillRole.CREAM,
                        compact = true
                    )
                }
            }
        }
    }
}

@Composable
internal fun FriendPenguinBadge(
    outfitSlots: Map<String, String> = mapOf("neck" to "outfit_neck_sage"),
    stage: PenguinGrowthStage = PenguinGrowthStage.EXPLORER,
    size: Dp = 54.dp
) {
    val colors = Palette.current
    val wavingPose = remember { SkeletonClipEvaluator.staticPose(PenguinAnimState.WAVING) }

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(colors.butterSoft.copy(alpha = 0.65f))
            .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.6f)), CircleShape)
    ) {
        PenguinRigView(
            pose = wavingPose,
            state = PenguinAnimState.WAVING,
            outfitSlots = outfitSlots,
            stage = stage,
            size = size * 0.94f,
            showGroundShadow = false
        )
    }
}

private fun shortGreetVerb(raw: String): String {
    val asciiIdx = raw.indexOf('(')
    if (asciiIdx > 0) return raw.substring(0, asciiIdx).trim()
    val cjkIdx = raw.indexOf('（')
    if (cjkIdx > 0) return raw.substring(0, cjkIdx).trim()
    return raw
}

internal fun copyTextToClipboard(context: Context, text: String) {
    val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText("PeelPage Code", text))
}
