package com.peelpage.penguinjournal.feature.market

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WaxSealBadge
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.InteractivePenguinView
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinRigPropOverride
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState

internal data class WinbackOfferPresentation(
    val displayPrice: String,
    val renewalPrice: String,
    val monthlyEquivalentText: String,
    val discountPercent: Int
)

@Composable
internal fun PaywallWinbackSection(
    appState: PeelAppState,
    offerPresentation: WinbackOfferPresentation,
    allowMotion: Boolean,
    isRestoring: Boolean,
    isPurchasing: Boolean,
    onRestore: () -> Unit,
    onClaimOffer: () -> Unit,
    onDismiss: () -> Unit,
    onOpenPrivacy: () -> Unit,
    onOpenTerms: () -> Unit
) {
    val colors = Palette.current
    val lang = appState.languageCode
    val headline = L10n.format("paywallv2.winback.headline", lang, appState.penguinDisplayName)

    PaywallTopBar(
        languageCode = lang,
        isRestoring = isRestoring,
        onRestore = onRestore,
        onClose = onDismiss
    )

    WinbackHeroCard(
        appState = appState,
        discountPercent = offerPresentation.discountPercent,
        allowMotion = allowMotion
    )

    Text(
        text = headline,
        style = PeelTypography.pageTitle,
        color = colors.ink,
        textAlign = TextAlign.Center
    )

    WinbackOfferTicket(
        offer = offerPresentation,
        languageCode = lang
    )

    WinbackHighlightsCard(languageCode = lang)

    WinbackCtaFooter(
        offer = offerPresentation,
        isPurchasing = isPurchasing,
        languageCode = lang,
        onClaimOffer = onClaimOffer,
        onDecline = onDismiss,
        onOpenPrivacy = onOpenPrivacy,
        onOpenTerms = onOpenTerms
    )

    Spacer(modifier = Modifier.height(12.dp))
}

@Composable
private fun WinbackHeroCard(
    appState: PeelAppState,
    discountPercent: Int,
    allowMotion: Boolean
) {
    val context = LocalContext.current
    val colors = Palette.current
    val cardShape = remember { RoundedCornerShape(22.dp) }
    val floorBmp = remember(context) { AssetBitmapCache.load(context, "scene_floor_oak") }

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 12.dp)
    ) {
        Box(
            contentAlignment = Alignment.BottomCenter,
            modifier = Modifier.padding(bottom = 10.dp)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(width = 248.dp, height = 158.dp)
                    .shadow(10.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                    .clip(cardShape)
                    .border(BorderStroke(5.dp, colors.paperCream), cardShape)
                    .border(BorderStroke(1.4.dp, colors.coral.copy(alpha = 0.68f)), cardShape)
            ) {
                AuroraNightSkyCanvas(
                    animated = allowMotion,
                    modifier = Modifier.fillMaxSize()
                )

                Box(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .height(30.dp)
                ) {
                    if (floorBmp != null) {
                        Image(
                            bitmap = floorBmp,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(colors.woodWarm)
                        )
                    }
                }
            }

            InteractivePenguinView(
                penguinState = appState.penguinState,
                baseState = PenguinAnimState.WAVING,
                propOverride = PenguinRigPropOverride.royal,
                size = 132.dp,
                allowDrag = false,
                allowWander = false,
                showGroundShadow = false,
                modifier = Modifier.offset(y = 12.dp)
            )
        }

        WaxSealBadge(
            text = "-$discountPercent%",
            size = 76.dp,
            rotationDegrees = 9f,
            tint = colors.coral,
            useCustomTintOnly = true,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(x = 114.dp, y = (-14).dp)
        )
    }
}

@Composable
private fun WinbackOfferTicket(
    offer: WinbackOfferPresentation,
    languageCode: String
) {
    val colors = Palette.current
    val outerShape = remember { CottonTicketShape(cornerRadiusDp = 15f, notchRadiusDp = 8.5f) }
    val ribbonShape = remember { BestValueRibbonShape() }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 8.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 86.dp)
                .shadow(7.dp, outerShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(outerShape)
                .background(colors.butterSoft)
                .border(BorderStroke(2.3.dp, colors.coral.copy(alpha = 0.9f)), outerShape)
                .drawBehind {
                    val innerPath = CottonTicketShape.buildTicketPath(
                        totalW = size.width,
                        totalH = size.height,
                        insetPx = 4.5.dp.toPx(),
                        rawCr = 15.dp.toPx(),
                        rawNr = 8.5.dp.toPx()
                    )
                    drawPath(
                        path = innerPath,
                        color = colors.coral.copy(alpha = 0.42f),
                        style = Stroke(
                            width = 0.9.dp.toPx(),
                            pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                        )
                    )
                }
        ) {
            PaperGrainOverlay(opacity = 0.045f, seed = 0x57494E42L, modifier = Modifier.matchParentSize())

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 16.dp)
            ) {
                Column(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = L10n.text("paywallv2.winback.planTitle", languageCode),
                        style = PeelTypography.handwritten(22f),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = offer.monthlyEquivalentText,
                        style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                        color = colors.coral,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Column(
                    horizontalAlignment = Alignment.End,
                    verticalArrangement = Arrangement.spacedBy(1.dp),
                    modifier = Modifier.padding(top = 10.dp)
                ) {
                    Text(
                        text = offer.renewalPrice,
                        style = PeelTypography.fishDigits.copy(
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            textDecoration = TextDecoration.LineThrough
                        ),
                        color = colors.inkTertiary,
                        maxLines = 1
                    )
                    Row(
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.spacedBy(3.dp)
                    ) {
                        Text(
                            text = offer.displayPrice,
                            style = PeelTypography.fishDigits.copy(fontSize = 27.sp, fontWeight = FontWeight.Bold),
                            color = colors.ink,
                            maxLines = 1
                        )
                        Text(
                            text = L10n.text("paywallv2.winback.firstYearUnit", languageCode),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary,
                            maxLines = 1,
                            modifier = Modifier.padding(bottom = 3.dp)
                        )
                    }
                }
            }
        }

        Text(
            text = L10n.text("paywallv2.winback.badge", languageCode),
            style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.Bold),
            color = colors.stickerWhite,
            maxLines = 1,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 3.dp, y = (-9).dp)
                .shadow(2.dp, ribbonShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(ribbonShape)
                .background(colors.coral)
                .padding(start = 14.dp, end = 12.dp, top = 4.dp, bottom = 4.dp)
        )
    }
}

@Composable
private fun WinbackHighlightsCard(languageCode: String) {
    val colors = Palette.current
    val items = remember {
        listOf(
            UIStickerAsset.BADGE_PRO_CROWN.key to "android.paywallv2.winback.perk1",
            UIStickerAsset.BADGE_FISH_COIN.key to "paywallv2.winback.perk2",
            "stk_mood_star" to "paywallv2.winback.perk3"
        )
    }

    DeckledPaperCard(
        seed = 91,
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items.forEachIndexed { index, (assetKey, labelKey) ->
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    StickerArtwork(assetKey = assetKey, size = 32.dp)
                    Text(
                        text = L10n.text(labelKey, languageCode),
                        style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                }
                if (index < items.lastIndex) {
                    HorizontalDivider(color = colors.stitchLine.copy(alpha = 0.45f))
                }
            }
        }
    }
}

@Composable
private fun WinbackCtaFooter(
    offer: WinbackOfferPresentation,
    isPurchasing: Boolean,
    languageCode: String,
    onClaimOffer: () -> Unit,
    onDecline: () -> Unit,
    onOpenPrivacy: () -> Unit,
    onOpenTerms: () -> Unit
) {
    val colors = Palette.current
    val ctaLabel = L10n.format("paywallv2.winback.cta", languageCode, offer.displayPrice)
    val renewNotice = L10n.format(
        "android.paywallv2.winback.autoRenew",
        languageCode,
        offer.displayPrice,
        offer.renewalPrice
    )

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 2.dp)
    ) {
        StitchedPillButton(
            text = ctaLabel,
            onClick = onClaimOffer,
            role = StitchedPillRole.PRIMARY,
            fullWidth = true,
            enabled = !isPurchasing
        )

        Text(
            text = L10n.text("paywallv2.winback.decline", languageCode),
            style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .defaultMinSize(minWidth = 120.dp, minHeight = 40.dp)
                .clickable(onClick = onDecline)
                .padding(vertical = 8.dp)
        )

        Text(
            text = renewNotice,
            style = PeelTypography.caption(),
            color = colors.inkSecondary,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth()
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                text = L10n.text("paywallv2.privacyLink", languageCode),
                style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                color = colors.inkSecondary,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable(onClick = onOpenPrivacy)
                    .padding(vertical = 6.dp)
            )
            Text(
                text = "·",
                style = PeelTypography.caption(),
                color = colors.inkTertiary
            )
            Text(
                text = L10n.text("paywallv2.termsLink", languageCode),
                style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                color = colors.inkSecondary,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable(onClick = onOpenTerms)
                    .padding(vertical = 6.dp)
            )
        }
    }
}
