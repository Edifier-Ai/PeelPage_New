package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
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
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdOutcome
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdPlacement
import com.peelpage.penguinjournal.core.platform.ads.RewardedAdService
import kotlinx.coroutines.launch
import kotlin.math.max

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FishShortfallReplenishSheet(
    shortfall: Int,
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
        ) {
            PaperGrainOverlay(opacity = 0.05f, modifier = Modifier.matchParentSize())

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 20.dp)
            ) {
                MarketSheetTopBar(
                    title = "",
                    closeLabel = L10n.text("common.close", lang),
                    onClose = onDismiss
                )

                FishShortfallCardBody(
                    shortfall = max(1, shortfall),
                    appStore = appStore,
                    appState = appState,
                    rewardedAdService = rewardedAdService,
                    callbacks = callbacks,
                    onDismiss = onDismiss,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp)
                )
            }
        }
    }
}

@Composable
private fun FishShortfallCardBody(
    shortfall: Int,
    appStore: PeelAppStore,
    appState: PeelAppState,
    rewardedAdService: RewardedAdService,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    val userId = appState.profile.revenuecatAppUserId
    val limit = RewardedAdPlacement.FISH_SHORTFALL_TOP_UP.dailyLimit ?: 1

    var adQuotaTick by remember { mutableIntStateOf(0) }
    val targetFishCost = rememberSaveable(shortfall) { appState.fishBalance + max(1, shortfall) }
    val liveShortfall = (targetFishCost - appState.fishBalance).coerceAtLeast(0)
    var isWatching by remember { mutableStateOf(false) }
    val adReadinessVersion by rewardedAdService.adReadinessVersion.collectAsState()

    LaunchedEffect(liveShortfall) {
        if (liveShortfall <= 0) {
            onDismiss()
        }
    }

    val remaining = remember(userId, adQuotaTick) {
        rewardedAdService.remainingToday(userId, RewardedAdPlacement.FISH_SHORTFALL_TOP_UP)
    }
    val adReady = remember(adReadinessVersion, appState.isPro) {
        rewardedAdService.isPlacementReady(
            placement = RewardedAdPlacement.FISH_SHORTFALL_TOP_UP,
            isPro = appState.isPro
        )
    }
    LaunchedEffect(adReady, appState.isPro) {
        if (!adReady && !appState.isPro) {
            rewardedAdService.preload(RewardedAdPlacement.FISH_SHORTFALL_TOP_UP)
        }
    }
    val nextJournalFish = remember(appState.entries, appState.isPro, appState.fishBalance) {
        appStore.nextFullJournalRewardEstimate()
    }

    val adButtonLabel = when {
        remaining <= 0 -> L10n.format("fish.shortfall.adExhausted", lang, limit, limit)
        !adReady -> L10n.text("ad.unavailableShort", lang)
        isWatching -> L10n.text("ad.watchingShort", lang)
        appState.isPro -> L10n.format(
            "fish.shortfall.proClaim",
            lang,
            RewardedAdPlacement.SHORTFALL_FISH_GRANT,
            remaining,
            limit
        )
        else -> L10n.format(
            "fish.shortfall.watchAd",
            lang,
            RewardedAdPlacement.SHORTFALL_FISH_GRANT,
            remaining,
            limit
        )
    }

    val leadingSticker = if (remaining > 0 && !isWatching && appState.isPro) {
        UIStickerAsset.BADGE_PRO_CROWN.key
    } else {
        null
    }

    fun handleWatchOrClaimTopUp() {
        if (remaining <= 0 || isWatching || !adReady) return
        isWatching = true
        scope.launch {
            val outcome = rewardedAdService.presentOrBypass(
                userId = userId,
                placement = RewardedAdPlacement.FISH_SHORTFALL_TOP_UP,
                isPro = appState.isPro
            )
            isWatching = false
            adQuotaTick += 1
            if (outcome is RewardedAdOutcome.AdUnavailable) {
                callbacks.onShowToast(L10n.text("ad.unavailableShort", lang), null, null, null)
                return@launch
            }
            if (outcome !is RewardedAdOutcome.Rewarded) return@launch
            val granted = appStore.grantAdFishTopUp()
            if (granted <= 0) return@launch
            SoundPlayer.play(EditorSFX.FISH_CHIME)
            PeelHaptics.celebrate(context)
            callbacks.onShowToast(
                L10n.format("fish.shortfall.claimedToast", lang, granted),
                UIStickerAsset.BADGE_FISH_COIN.key,
                null,
                null
            )
            if (targetFishCost - (appState.fishBalance + granted) <= 0) {
                onDismiss()
            }
        }
    }

    Box(modifier = modifier.fillMaxWidth()) {
        DeckledPaperCard(
            seed = 41,
            contentPadding = PaddingValues(18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                FishShortfallHeaderRow(
                    shortfall = liveShortfall,
                    languageCode = lang
                )

                StitchedPillButton(
                    text = adButtonLabel,
                    onClick = ::handleWatchOrClaimTopUp,
                    role = if (remaining > 0 && adReady) StitchedPillRole.PRIMARY else StitchedPillRole.CREAM,
                    fullWidth = true,
                    enabled = remaining > 0 && adReady && !isWatching,
                    leadingSticker = leadingSticker,
                    trailingSticker = UIStickerAsset.BADGE_FISH_COIN.key
                )

                StitchedPillButton(
                    text = if (nextJournalFish > 0) {
                        L10n.format("fish.shortfall.writeJournal", lang, nextJournalFish)
                    } else {
                        L10n.text("fish.shortfall.dailyCapReached", lang)
                    },
                    onClick = {
                        onDismiss()
                        callbacks.onOpenTodayCompose(null, null)
                    },
                    role = if (nextJournalFish > 0) StitchedPillRole.WARM else StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    enabled = nextJournalFish > 0,
                    trailingSticker = UIStickerAsset.NAV_JOURNAL.key
                )

                if (!appState.isPro) {
                    StitchedPillButton(
                        text = L10n.text("fish.shortfall.openPro", lang),
                        onClick = {
                            onDismiss()
                            callbacks.onOpenPaywall()
                        },
                        role = StitchedPillRole.SAGE,
                        compact = true,
                        fullWidth = true,
                        trailingSticker = UIStickerAsset.BADGE_PRO_CROWN.key
                    )
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.CORAL,
            width = 68.dp,
            height = 18.dp,
            rotationDegrees = 22f,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 8.dp, y = (-6).dp)
        )
    }

    Spacer(modifier = Modifier.height(4.dp))
}

@Composable
private fun FishShortfallHeaderRow(
    shortfall: Int,
    languageCode: String
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(52.dp)
                .clip(CircleShape)
                .background(colors.butterSoft)
        ) {
            StickerImageView(
                asset = UIStickerAsset.BADGE_FISH_COIN,
                size = 38.dp,
                modifier = Modifier.graphicsLayer { rotationZ = -6f }
            )
        }

        Text(
            text = L10n.format("fish.shortfall.title", languageCode, shortfall),
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}
