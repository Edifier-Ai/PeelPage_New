package com.peelpage.penguinjournal.feature.journal

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.core.content.FileProvider
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.world.AdventureCatalog
import com.peelpage.penguinjournal.core.domain.world.DayPhase
import java.io.File
import java.io.FileOutputStream
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.UUID

// Why: Dedicated FileProvider subclass prevents manifest merger collisions with other feature modules.
class JournalExportFileProvider : FileProvider()

internal object JournalShareHelper {
    private const val EXPORT_DIR_NAME = "exports"

    fun exportDirectory(context: Context): File =
        File(context.cacheDir, EXPORT_DIR_NAME).apply { mkdirs() }

    fun writeBitmapPng(context: Context, bitmap: Bitmap, prefix: String): File? = runCatching {
        val cleanPrefix = prefix.replace(Regex("[^A-Za-z0-9_-]"), "-").ifBlank { "PeelPage" }
        val suffix = UUID.randomUUID().toString().take(6)
        val outFile = File(exportDirectory(context), "$cleanPrefix-$suffix.png")
        FileOutputStream(outFile).use { stream ->
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
        }
        outFile
    }.getOrNull()

    fun uriForFile(context: Context, file: File): Uri =
        FileProvider.getUriForFile(context, "${context.packageName}.journal.fileprovider", file)

    fun shareFile(context: Context, file: File, mimeType: String, chooserTitle: String) {
        val uri = runCatching { uriForFile(context, file) }.getOrNull() ?: return
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri(chooserTitle, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(sendIntent, chooserTitle).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        runCatching { context.startActivity(chooser) }
    }
}

internal object JournalDateFormatter {
    fun greetingKey(nowMillis: Long = System.currentTimeMillis()): String =
        when (DayPhase.from(nowMillis)) {
            DayPhase.DAWN, DayPhase.MORNING -> "home.greeting.morning"
            DayPhase.AFTERNOON -> "home.greeting.afternoon"
            DayPhase.EVENING, DayPhase.NIGHT -> "home.greeting.evening"
        }

    fun todayHeaderDate(nowMillis: Long, lang: String): String {
        val locale = L10n.localeFor(lang)
        val date = Instant.ofEpochMilli(nowMillis).atZone(ZoneId.systemDefault()).toLocalDate()
        val pattern = if (isCjk(lang)) "MMM d EEEE" else "EEEE, MMM d"
        return DateTimeFormatter.ofPattern(pattern, locale).format(date)
    }

    fun narrowWeekday(dayKey: String, lang: String): String {
        val date = DateKeys.parse(dayKey) ?: return ""
        return date.dayOfWeek.getDisplayName(TextStyle.NARROW, L10n.localeFor(lang))
    }

    fun dayNumber(dayKey: String): String {
        val date = DateKeys.parse(dayKey) ?: return dayKey.takeLast(2)
        return date.dayOfMonth.toString()
    }

    fun editorHeaderDate(dayKey: String, lang: String): String {
        val date = DateKeys.parse(dayKey) ?: return dayKey
        val locale = L10n.localeFor(lang)
        val pattern = if (isCjk(lang)) "yyyy MMM d" else "MMM d, yyyy"
        return DateTimeFormatter.ofPattern(pattern, locale).format(date)
    }

    fun shortEntryDate(dayKey: String, lang: String): String {
        val date = DateKeys.parse(dayKey) ?: return dayKey
        val locale = L10n.localeFor(lang)
        val pattern = if (isCjk(lang)) "MMM d EEE" else "EEE, MMM d"
        return DateTimeFormatter.ofPattern(pattern, locale).format(date)
    }

    fun timeHm(epochMillis: Long, lang: String): String {
        val locale = L10n.localeFor(lang)
        val zdt = Instant.ofEpochMilli(epochMillis).atZone(ZoneId.systemDefault())
        return DateTimeFormatter.ofPattern("HH:mm", locale).format(zdt)
    }

    fun entryCardTimestamp(
        entryDateKey: String,
        createdAtMillis: Long,
        todayKey: String,
        sameDayCount: Int,
        lang: String
    ): String {
        val timeText = timeHm(createdAtMillis, lang)
        if (entryDateKey == todayKey) {
            return "${L10n.text("home.todayPrefix", lang)} $timeText"
        }
        val dateText = shortEntryDate(entryDateKey, lang)
        return if (sameDayCount > 1) "$dateText · $timeText" else dateText
    }

    fun monthYearTitle(monthKey: String, lang: String): String {
        val parts = monthKey.split("-")
        if (parts.size != 2) return monthKey
        val year = parts[0].toIntOrNull() ?: return monthKey
        val month = parts[1].toIntOrNull() ?: return monthKey
        val ym = runCatching { YearMonth.of(year, month) }.getOrNull() ?: return monthKey
        val date = LocalDate.of(ym.year, ym.month, 1)
        val locale = L10n.localeFor(lang)
        val pattern = if (isCjk(lang)) "yyyy MMMM" else "MMMM yyyy"
        return DateTimeFormatter.ofPattern(pattern, locale).format(date)
    }

    private fun isCjk(lang: String): Boolean {
        val lower = lang.lowercase()
        return lower.startsWith("zh") || lower.startsWith("ja") || lower.startsWith("ko")
    }
}

internal object JournalOwnershipResolver {
    fun allOwnedStickerKeys(appState: PeelAppState): Set<String> {
        val keys = HashSet<String>(appState.ownedStickerKeys)
        for (item in appState.shopItems) {
            val isGachaPrize = item.id.startsWith("gacha_") && item.id != "gacha_antarctic_box"
            if (!isGachaPrize) continue
            val owned = (appState.ownedItemQuantities[item.id] ?: 0) > 0 ||
                appState.gachaOwnedIds.contains(item.id)
            if (owned) {
                keys += resolvedGachaAssetKey(item)
            }
        }
        for (custom in appState.customStickers) {
            keys += "custom_${custom.id}"
        }
        for (postcard in appState.penguinState.postcards) {
            val landmarkId = postcard.substringBefore(":")
            AdventureCatalog.landmark(landmarkId)?.postcardAssetKey?.let { key ->
                keys += key
            }
        }
        return keys
    }

    fun ownedGachaItems(appState: PeelAppState): List<ShopItem> =
        appState.shopItems.filter { item ->
            val isPrize = item.id.startsWith("gacha_") && item.id != "gacha_antarctic_box"
            val isOwned = (appState.ownedItemQuantities[item.id] ?: 0) > 0 ||
                appState.gachaOwnedIds.contains(item.id)
            isPrize && isOwned
        }

    fun resolvedGachaAssetKey(item: ShopItem): String = when (item.id) {
        "gacha_aurora_seal" -> "stk_item_gacha_seal"
        "gacha_snow_globe" -> "stk_item_gacha_globe"
        "gacha_polaroid_aurora" -> "stk_item_gacha_frame"
        "gacha_crown_penguin" -> "stk_item_gacha_crown"
        "gacha_ice_tea", "gacha_aurora_tea" -> "stk_item_gacha_tea"
        "gacha_star_lantern" -> "stk_decor_slot_lantern"
        "gacha_knit_hat" -> "stk_outfit_head_knit"
        "gacha_crystal_igloo" -> "stk_decor_window_crystal"
        "gacha_igloo_teapot" -> "stk_item_gacha_teapot"
        "gacha_aurora_muffin" -> "stk_item_gacha_muffin"
        "gacha_wooden_sled" -> "stk_item_gacha_sled"
        "gacha_message_bottle" -> "stk_item_gacha_bottle"
        "gacha_sailor_collar" -> "stk_outfit_neck_sailor"
        "gacha_music_carousel" -> "stk_item_gacha_carousel"
        "gacha_celestial_orrery" -> "stk_item_gacha_orrery"
        "gacha_aurora_wings" -> "stk_outfit_aura_aurora"
        else -> item.assetKey.ifBlank { item.id }
    }
}
