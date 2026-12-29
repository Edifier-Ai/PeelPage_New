package com.peelpage.penguinjournal.core.designsystem.component

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.AutoFixHigh
import androidx.compose.material.icons.rounded.CardGiftcard
import androidx.compose.material.icons.rounded.Chair
import androidx.compose.material.icons.rounded.Checkroom
import androidx.compose.material.icons.rounded.Cookie
import androidx.compose.material.icons.rounded.Mail
import androidx.compose.material.icons.rounded.SetMeal
import androidx.compose.material.icons.rounded.StickyNote2
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.items.ShopItemKind
import com.peelpage.penguinjournal.core.domain.penguin.PenguinOutfitMetadata
import com.peelpage.penguinjournal.core.domain.progress.GachaEngine
import com.peelpage.penguinjournal.core.domain.progress.GachaPoolEntry
import com.peelpage.penguinjournal.core.domain.world.RoomDecorMetadata
import com.peelpage.penguinjournal.core.domain.world.RoomSlot

enum class AssetCategoryKind(val rawValue: String) {
    STICKER("sticker"),
    FISH("fish"),
    FOOD("food"),
    OUTFIT("outfit"),
    DECOR("decor"),
    KEEPSAKE("keepsake"),
    CONSUMABLE("consumable"),
    BUNDLE("bundle"),
    POSTCARD("postcard");

    val titleKey: String
        get() = "badge.kind.$rawValue"

    val icon: ImageVector
        get() = when (this) {
            STICKER -> Icons.Rounded.StickyNote2
            FISH -> Icons.Rounded.SetMeal
            FOOD -> Icons.Rounded.Cookie
            OUTFIT -> Icons.Rounded.Checkroom
            DECOR -> Icons.Rounded.Chair
            KEEPSAKE -> Icons.Rounded.AutoAwesome
            CONSUMABLE -> Icons.Rounded.AutoFixHigh
            BUNDLE -> Icons.Rounded.CardGiftcard
            POSTCARD -> Icons.Rounded.Mail
        }

    data class BadgePalette(
        val fill: Color,
        val border: Color,
        val iconTint: Color
    )

    fun palette(colors: PeelColors): BadgePalette = when (this) {
        STICKER -> BadgePalette(
            fill = colors.lavenderSoft,
            border = colors.lavender.copy(alpha = if (colors.isDark) 0.72f else 0.65f),
            iconTint = colors.lavender
        )
        FISH -> BadgePalette(
            fill = colors.butterSoft,
            border = colors.fish.copy(alpha = if (colors.isDark) 0.72f else 0.80f),
            iconTint = if (colors.isDark) colors.fish else colors.woodDark
        )
        FOOD -> BadgePalette(
            fill = colors.butterSoft,
            border = colors.woodWarm.copy(alpha = if (colors.isDark) 0.85f else 0.90f),
            iconTint = colors.woodDark
        )
        OUTFIT -> BadgePalette(
            fill = colors.coral.copy(alpha = if (colors.isDark) 0.26f else 0.17f),
            border = colors.coral.copy(alpha = if (colors.isDark) 0.72f else 0.65f),
            iconTint = colors.coral
        )
        DECOR -> BadgePalette(
            fill = colors.sageSoft,
            border = colors.waxSage.copy(alpha = 0.72f),
            iconTint = colors.waxSage
        )
        KEEPSAKE -> BadgePalette(
            fill = colors.glacierSoft,
            border = colors.polar.copy(alpha = if (colors.isDark) 0.68f else 0.45f),
            iconTint = colors.polar
        )
        CONSUMABLE -> BadgePalette(
            fill = colors.lavenderSoft,
            border = colors.lavender.copy(alpha = if (colors.isDark) 0.72f else 0.65f),
            iconTint = colors.lavender
        )
        BUNDLE -> BadgePalette(
            fill = colors.coral.copy(alpha = if (colors.isDark) 0.26f else 0.17f),
            border = colors.coral.copy(alpha = if (colors.isDark) 0.72f else 0.65f),
            iconTint = colors.coral
        )
        POSTCARD -> BadgePalette(
            fill = colors.glacierSoft,
            border = colors.polar.copy(alpha = if (colors.isDark) 0.68f else 0.45f),
            iconTint = colors.polar
        )
    }

    companion object {
        fun from(shopItem: ShopItem): AssetCategoryKind = when (shopItem.kind) {
            ShopItemKind.FOOD -> FOOD
            ShopItemKind.OUTFIT -> OUTFIT
            ShopItemKind.CONSUMABLE, ShopItemKind.GACHA -> CONSUMABLE
            ShopItemKind.BUNDLE -> BUNDLE
            ShopItemKind.DECOR -> {
                val slot = RoomDecorMetadata.parse(shopItem.metadataJSON)?.resolvedSlot
                if (slot == RoomSlot.KEEPSAKE ||
                    shopItem.id == "pro_monthly_gift_item" ||
                    shopItem.id == "item_aurora_snow_charm"
                ) {
                    KEEPSAKE
                } else {
                    DECOR
                }
            }
        }

        fun from(gachaEntry: GachaPoolEntry, catalogItems: List<ShopItem>): AssetCategoryKind {
            val canonical = GachaEngine.canonicalPrizeID(gachaEntry.id)
            val direct = catalogItems.firstOrNull { it.id == canonical }
            if (direct != null) return from(direct)
            val fallbackId = gachaEntry.resolvedRewardShopItemID
            val fallback = catalogItems.firstOrNull { it.id == fallbackId }
            if (fallback != null) return from(fallback)
            return when {
                gachaEntry.assetKey.startsWith("stk_outfit_") -> OUTFIT
                gachaEntry.assetKey.startsWith("stk_decor_") -> DECOR
                else -> KEEPSAKE
            }
        }

        fun slotTitleKey(shopItem: ShopItem): String? = when (shopItem.kind) {
            ShopItemKind.DECOR -> RoomDecorMetadata.parse(shopItem.metadataJSON)?.resolvedSlot?.titleKey
            ShopItemKind.OUTFIT -> PenguinOutfitMetadata.parse(shopItem.metadataJSON)?.slot?.titleKey
            else -> null
        }
    }
}

@Composable
fun AssetCategoryBadge(
    kind: AssetCategoryKind,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    languageCode: String = LocalLanguageCode.current
) {
    val colors = Palette.current
    val palette = kind.palette(colors)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(if (compact) 3.dp else 4.dp),
        modifier = modifier
            .clip(CircleShape)
            .background(palette.fill)
            .border(
                BorderStroke(if (compact) 0.85.dp else 0.95.dp, palette.border),
                CircleShape
            )
            .padding(
                horizontal = if (compact) 6.dp else 8.dp,
                vertical = if (compact) 2.5.dp else 3.5.dp
            )
    ) {
        if (kind == AssetCategoryKind.FISH) {
            StickerImageView(
                asset = UIStickerAsset.BADGE_FISH_COIN,
                size = if (compact) 11.dp else 13.dp
            )
        } else {
            Icon(
                imageVector = kind.icon,
                contentDescription = null,
                tint = palette.iconTint,
                modifier = Modifier.size(if (compact) 10.dp else 11.5.dp)
            )
        }
        Text(
            text = L10n.text(kind.titleKey, languageCode),
            style = PeelTypography.body(
                sizeSp = if (compact) 10f else 11f,
                weight = FontWeight.Bold
            ),
            color = colors.ink,
            maxLines = 1,
            softWrap = false
        )
    }
}

@Composable
fun LabeledGiftTile(
    assetKey: String,
    kind: AssetCategoryKind,
    caption: String,
    modifier: Modifier = Modifier,
    artworkSize: Dp = 60.dp,
    tiltDegrees: Float = 0f,
    captionIsNumeric: Boolean = false,
    languageCode: String = LocalLanguageCode.current
) {
    val colors = Palette.current
    val palette = kind.palette(colors)
    val cardFill = if (colors.isDark) colors.elevated else colors.paperCream
    val cardShape = RoundedCornerShape(18.dp)

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier
            .shadow(4.dp, cardShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(cardShape)
            .background(cardFill)
            .drawBehind {
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.75f),
                    cornerRadius = CornerRadius(18.dp.toPx(), 18.dp.toPx()),
                    style = Stroke(
                        width = 1.1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
            .padding(11.dp)
    ) {
        Row(modifier = Modifier.fillMaxWidth()) {
            AssetCategoryBadge(kind = kind, compact = false, languageCode = languageCode)
            Spacer(modifier = Modifier.weight(1f))
        }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .padding(vertical = 2.dp)
                .size(artworkSize + 14.dp)
                .clip(CircleShape)
                .background(palette.fill.copy(alpha = if (colors.isDark) 0.72f else 0.85f))
        ) {
            StickerArtwork(
                assetKey = assetKey,
                size = artworkSize,
                modifier = Modifier.graphicsLayer { rotationZ = tiltDegrees }
            )
        }

        Text(
            text = caption,
            style = if (captionIsNumeric) {
                PeelTypography.fishDigits.copy(fontSize = 16.sp, fontWeight = FontWeight.Bold)
            } else {
                PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Bold)
            },
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun CompactRewardChip(
    assetKey: String,
    kind: AssetCategoryKind,
    label: String,
    modifier: Modifier = Modifier,
    owned: Boolean = false,
    languageCode: String = LocalLanguageCode.current
) {
    val colors = Palette.current
    val cardFill = if (colors.isDark) colors.elevated else colors.paperCream
    val chipShape = RoundedCornerShape(12.dp)

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
        modifier = modifier
            .clip(chipShape)
            .background(cardFill)
            .border(0.9.dp, colors.stitchLine.copy(alpha = 0.65f), chipShape)
            .padding(horizontal = 8.dp, vertical = 6.dp)
    ) {
        StickerArtwork(assetKey = assetKey, size = 30.dp)
        Column(
            verticalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.weight(1f, fill = false)
        ) {
            AssetCategoryBadge(kind = kind, compact = true, languageCode = languageCode)
            Text(
                text = label,
                style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (owned) {
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = null,
                tint = colors.waxSage,
                modifier = Modifier.size(14.dp)
            )
        }
    }
}
