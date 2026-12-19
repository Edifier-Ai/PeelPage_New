package com.peelpage.penguinjournal.core.domain.catalog

import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import com.peelpage.penguinjournal.core.domain.penguin.IsoTimestamps
import com.peelpage.penguinjournal.core.domain.pricing.PackPrice
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class StickerItem(
    val id: String = "",
    @SerialName("item_key") val itemKey: String,
    @SerialName("asset_url") val assetUrl: String? = null,
    @SerialName("image_url") val imageUrl: String? = null,
    @SerialName("thumbnail_url") val thumbnailUrl: String? = null,
    @SerialName("is_mood_eligible") val isMoodEligible: Boolean = false,
    @SerialName("asset_version") val assetVersion: Int = 1,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap()
) {
    val resolvedRemoteUrl: String?
        get() = imageUrl?.takeIf { it.isNotBlank() }
            ?: thumbnailUrl?.takeIf { it.isNotBlank() }
            ?: assetUrl?.takeIf { it.isNotBlank() }

    fun title(language: String): String =
        ShopItem.resolveLocalized(titleI18n, language) ?: itemKey
}

@Serializable
data class StickerPack(
    val id: String,
    val slug: String,
    val category: String = "stickers",
    val status: String = "published",
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("description_i18n") val descriptionI18n: Map<String, String> = emptyMap(),
    @SerialName("cover_asset_key") val coverAssetKey: String = "",
    @SerialName("cover_image_url") val coverImageUrl: String? = null,
    @SerialName("badge_tag") val badgeTag: String? = null,
    @SerialName("regular_price_fish") val regularPriceFish: Int = 0,
    @SerialName("pro_price_fish") val proPriceFish: Int = 0,
    @SerialName("sale_price_fish") val salePriceFish: Int? = null,
    @SerialName("sale_until") val saleUntilIso: String? = null,
    @SerialName("is_pro_exclusive") val isProExclusive: Boolean = false,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("available_from") val availableFromIso: String? = null,
    @SerialName("available_until") val availableUntilIso: String? = null,
    @SerialName("creator_name") val creatorName: String? = null,
    @SerialName("author_name") val authorName: String? = null,
    @SerialName("author_url") val authorUrl: String? = null,
    val items: List<StickerItem> = emptyList()
) {
    val isAvailable: Boolean
        get() = isAvailableAt(System.currentTimeMillis())

    val resolvedAuthorName: String?
        get() = authorName?.takeIf { it.isNotBlank() } ?: creatorName?.takeIf { it.isNotBlank() }

    val saleUntilEpochMillis: Long?
        get() = IsoTimestamps.parseOrNull(saleUntilIso)

    fun isAvailableAt(nowEpochMillis: Long): Boolean {
        if (status != "published") return false
        val fromOk = availableFromIso?.takeIf { it.isNotBlank() }
            ?.let { raw -> IsoTimestamps.parseOrNull(raw)?.let { it <= nowEpochMillis } ?: true }
            ?: true
        val untilOk = availableUntilIso?.takeIf { it.isNotBlank() }
            ?.let { raw -> IsoTimestamps.parseOrNull(raw)?.let { it >= nowEpochMillis } ?: true }
            ?: true
        return fromOk && untilOk
    }

    val packPrice: PackPrice
        get() = PackPrice(
            regularPriceFish = regularPriceFish,
            proPriceFish = proPriceFish,
            isProExclusive = isProExclusive,
            isAvailable = isAvailable
        )

    fun title(language: String): String =
        ShopItem.resolveLocalized(titleI18n, language) ?: slug

    fun detail(language: String): String =
        ShopItem.resolveLocalized(descriptionI18n, language) ?: ""
}

@Serializable
data class CatalogFile(
    val packs: List<StickerPack> = emptyList()
)

data class MoodEntry(
    val stickerId: String,
    val titleKey: String,
    val colorName: String
)

object MoodCatalog {
    val all: List<MoodEntry> = listOf(
        MoodEntry("stk_mood_happy", "mood.happy", "butterSoft"),
        MoodEntry("stk_mood_cozy", "mood.cozy", "lavenderSoft"),
        MoodEntry("stk_mood_calm", "mood.calm", "glacierSoft"),
        MoodEntry("stk_mood_coffee", "mood.coffee", "paperKraft"),
        MoodEntry("stk_mood_cocoa", "mood.cocoa", "butterSoft"),
        MoodEntry("stk_mood_rainy", "mood.rainy", "glacierSoft"),
        MoodEntry("stk_mood_star", "mood.star", "lavenderSoft"),
        MoodEntry("stk_mood_cheer", "mood.cheer", "sageSoft"),
        MoodEntry("stk_mood_sleepy", "mood.sleepy", "lavenderSoft"),
        MoodEntry("stk_mood_shy", "mood.shy", "accentCoralSoft"),
        MoodEntry("stk_mood_fish", "mood.fish", "butterSoft"),
        MoodEntry("stk_mood_writing", "mood.writing", "sageSoft"),
        MoodEntry("stk_mood_pancake", "mood.pancake", "butterSoft"),
        MoodEntry("stk_mood_campfire", "mood.campfire", "accentCoralSoft"),
        MoodEntry("stk_mood_umbrella", "mood.umbrella", "sageSoft"),
        MoodEntry("stk_mood_airmail", "mood.airmail", "glacierSoft")
    )

    fun entry(stickerId: String): MoodEntry =
        all.firstOrNull { it.stickerId == stickerId }
            ?: MoodEntry(stickerId, "mood.calm", "glacierSoft")

    fun colorName(stickerId: String): String = entry(stickerId).colorName

    fun titleKey(stickerId: String): String = entry(stickerId).titleKey
}

data class ActivityEntry(
    val id: String,
    val stickerId: String,
    val titleKey: String
)

object ActivityCatalog {
    val all: List<ActivityEntry> = listOf(
        "coffee",
        "walk",
        "reading",
        "work",
        "exercise",
        "friends",
        "cooking",
        "music",
        "rest",
        "movie"
    ).map { id ->
        ActivityEntry(
            id = id,
            stickerId = "stk_act_$id",
            titleKey = "journal.act.$id"
        )
    }
}

enum class JournalTypeface(val id: String, val titleKey: String) {
    SYSTEM("system", "font.system"),
    ROUNDED("rounded", "font.rounded"),
    AVENIR("avenir", "font.avenir"),
    NOTEWORTHY("noteworthy", "font.note"),
    SCRIPT("script", "font.script");

    companion object {
        fun fromId(id: String?): JournalTypeface =
            entries.firstOrNull { it.id == id } ?: ROUNDED
    }
}

data class PaperThemeEntry(
    val id: String,
    val titleKey: String,
    val artAssetKey: String?
)

object PaperThemeCatalog {
    val all: List<PaperThemeEntry> = listOf(
        PaperThemeEntry("paper_cream_default", "paper.cream", null),
        PaperThemeEntry("paper_oat_ruled", "paper.oat_ruled", "paper_art_oat_ruled"),
        PaperThemeEntry("paper_blush_floral", "paper.blush_floral", "paper_art_blush_floral"),
        PaperThemeEntry("paper_glacier_lined", "paper.glacier_lined", "paper_art_glacier_lined"),
        PaperThemeEntry("paper_sage_grid", "paper.grid", null),
        PaperThemeEntry("paper_polar_dots", "paper.dots", null),
        PaperThemeEntry("paper_kraft", "paper.kraft", null),
        PaperThemeEntry("paper_botanical_herb", "paper.botanical_herb", "paper_art_botanical_herb"),
        PaperThemeEntry("paper_lavender_dream", "paper.lavender_dream", "paper_art_lavender_dream"),
        PaperThemeEntry("paper_starry_parchment", "paper.starry_parchment", "paper_art_starry_parchment"),
        PaperThemeEntry("paper_honey_gingham", "paper.honey_gingham", "paper_art_honey_gingham"),
        PaperThemeEntry("paper_airmail_vintage", "paper.airmail_vintage", "paper_art_airmail_vintage"),
        PaperThemeEntry("paper_music_manuscript", "paper.music_manuscript", "paper_art_music_manuscript"),
        PaperThemeEntry("paper_matcha_washi", "paper.matcha_washi", "paper_art_matcha_washi")
    )
}

object PromptCatalog {
    val keys: List<String> = (0..7).map { "prompt.$it" }
}

@Serializable
data class JournalTemplate(
    val id: String,
    @SerialName("title_i18n") val titleI18n: Map<String, String> = emptyMap(),
    @SerialName("subtitle_i18n") val subtitleI18n: Map<String, String> = emptyMap(),
    @SerialName("body_outline_i18n") val bodyOutlineI18n: Map<String, String> = emptyMap(),
    @SerialName("paper_theme_id") val paperThemeId: String = "paper_cream_default",
    @SerialName("mood_sticker_id") val moodStickerId: String = "stk_mood_calm",
    @SerialName("preview_asset_key") val previewAssetKey: String = "",
    @SerialName("is_pro") val isPro: Boolean = false,
    @SerialName("sort_order") val sortOrder: Int = 0,
    val items: List<CanvasItem> = emptyList()
) {
    val effectiveArtworkKey: String
        get() = previewAssetKey.ifBlank { moodStickerId }
    fun title(language: String): String = ShopItem.resolveLocalized(titleI18n, language) ?: id
    fun subtitle(language: String): String = ShopItem.resolveLocalized(subtitleI18n, language) ?: ""
    fun bodyOutline(language: String): String = ShopItem.resolveLocalized(bodyOutlineI18n, language) ?: ""

    companion object {
        val bundledPresets: List<JournalTemplate> = listOf(
            JournalTemplate(
                id = "tpl_gratitude",
                titleI18n = mapOf(
                    "en" to "Three Small Gratitudes",
                    "zh" to "三件感恩小事",
                    "ja" to "小さな感謝3つ",
                    "ko" to "작은 감사 세 가지"
                ),
                subtitleI18n = mapOf(
                    "en" to "Warm daily highlights",
                    "zh" to "记录今日微小的温暖",
                    "ja" to "今日の温かい瞬間",
                    "ko" to "오늘의 따뜻한 순간"
                ),
                bodyOutlineI18n = mapOf(
                    "en" to "☐ Something warm today\n☐ Someone I appreciated\n☐ A quiet comfort",
                    "zh" to "☐ 今天一件温暖的小事\n☐ 想感谢的人或瞬间\n☐ 让心安静下来的片刻"
                ),
                paperThemeId = "paper_cream_default",
                moodStickerId = "stk_mood_star",
                isPro = false,
                sortOrder = 10,
                items = listOf(
                    CanvasItem(
                        id = "tpl_g_1",
                        type = "sticker",
                        stickerId = "stk_deco_gold_star",
                        x = 0.82,
                        y = 0.14,
                        widthRatio = 0.20,
                        rotationDeg = 8.0,
                        zIndex = 1
                    ),
                    CanvasItem(
                        id = "tpl_g_2",
                        type = "sticky_note",
                        frameStyleId = "sticky_butter",
                        caption = "✨ Little joy",
                        x = 0.70,
                        y = 0.56,
                        widthRatio = 0.36,
                        rotationDeg = -3.0,
                        zIndex = 2
                    )
                )
            ),
            JournalTemplate(
                id = "tpl_reflection",
                titleI18n = mapOf(
                    "en" to "Evening Reflection",
                    "zh" to "今日轻复盘",
                    "ja" to "夜の振り返り",
                    "ko" to "오늘의 돌아보기"
                ),
                subtitleI18n = mapOf(
                    "en" to "Unwind before sleep",
                    "zh" to "睡前放下思绪",
                    "ja" to "眠る前の整理",
                    "ko" to "잠들기 전 정리"
                ),
                bodyOutlineI18n = mapOf(
                    "en" to "Today's highlight:\n\nWhat I learned:\n\nTomorrow's gentle focus:",
                    "zh" to "今日高光时刻：\n\n今天的小收获：\n\n明天想专注的一件事："
                ),
                paperThemeId = "paper_oat_ruled",
                moodStickerId = "stk_mood_writing",
                isPro = false,
                sortOrder = 20,
                items = listOf(
                    CanvasItem(
                        id = "tpl_r_1",
                        type = "sticker",
                        stickerId = "stk_mood_writing",
                        x = 0.80,
                        y = 0.18,
                        widthRatio = 0.24,
                        rotationDeg = -5.0,
                        zIndex = 1
                    )
                )
            ),
            JournalTemplate(
                id = "tpl_weekend",
                titleI18n = mapOf(
                    "en" to "Weekend Memory Stub",
                    "zh" to "周末电影与漫步票根",
                    "ja" to "週末メモリー",
                    "ko" to "주말 추억 티켓"
                ),
                subtitleI18n = mapOf(
                    "en" to "Books, films & walks",
                    "zh" to "书影音与散步碎片",
                    "ja" to "映画や散歩の記録",
                    "ko" to "영화와 산책 기록"
                ),
                bodyOutlineI18n = mapOf(
                    "en" to "Watched / Read / Visited:\n\nFavorite scene or quote:",
                    "zh" to "看过的作品 / 走过的地方：\n\n最喜欢的一幕或台词："
                ),
                paperThemeId = "paper_blush_floral",
                moodStickerId = "stk_mood_pancake",
                isPro = false,
                sortOrder = 30,
                items = listOf(
                    CanvasItem(
                        id = "tpl_w_1",
                        type = "sticker",
                        stickerId = "stk_mood_pancake",
                        x = 0.24,
                        y = 0.16,
                        widthRatio = 0.24,
                        rotationDeg = -4.0,
                        zIndex = 1
                    ),
                    CanvasItem(
                        id = "tpl_w_2",
                        type = "sticker",
                        stickerId = "stk_deco_coral_heart",
                        x = 0.84,
                        y = 0.22,
                        widthRatio = 0.20,
                        rotationDeg = 6.0,
                        zIndex = 2
                    )
                )
            ),
            JournalTemplate(
                id = "tpl_cafe",
                titleI18n = mapOf(
                    "en" to "Café Log",
                    "zh" to "咖啡馆探店小记",
                    "ja" to "カフェノート",
                    "ko" to "카페 탐방 노트"
                ),
                subtitleI18n = mapOf(
                    "en" to "Aroma, pastry & corner seat",
                    "zh" to "风味、甜点与窗边座位",
                    "ja" to "香りとスイーツの記録",
                    "ko" to "향기와 디저트 기록"
                ),
                bodyOutlineI18n = mapOf(
                    "en" to "Order today:\n\nCorner atmosphere:\n\nTasting notes:",
                    "zh" to "今日点单：\n\n角落氛围：\n\n风味笔记："
                ),
                paperThemeId = "paper_sage_grid",
                moodStickerId = "stk_mood_coffee",
                isPro = true,
                sortOrder = 40,
                items = listOf(
                    CanvasItem(
                        id = "tpl_c_1",
                        type = "sticker",
                        stickerId = "stk_mood_pancake",
                        x = 0.80,
                        y = 0.18,
                        widthRatio = 0.24,
                        rotationDeg = 4.0,
                        zIndex = 1
                    )
                )
            ),
            JournalTemplate(
                id = "tpl_reset",
                titleI18n = mapOf(
                    "en" to "Gentle Emotional Reset",
                    "zh" to "情绪温柔急救包",
                    "ja" to "心の深呼吸",
                    "ko" to "마음 리셋 노트"
                ),
                subtitleI18n = mapOf(
                    "en" to "Breathe and let it land on paper",
                    "zh" to "深呼吸，把心事留在纸上",
                    "ja" to "気持ちを紙に預ける",
                    "ko" to "마음을 종이에 내려놓기"
                ),
                bodyOutlineI18n = mapOf(
                    "en" to "Right now I feel:\n\nOne thing I can let go of tonight:\n\nA small kindness for myself:",
                    "zh" to "此刻我的真实感受：\n\n今晚可以先放下的一件事：\n\n给自己的一份小照顾："
                ),
                paperThemeId = "paper_glacier_lined",
                moodStickerId = "stk_mood_rainy",
                isPro = false,
                sortOrder = 50,
                items = listOf(
                    CanvasItem(
                        id = "tpl_e_1",
                        type = "sticker",
                        stickerId = "stk_mood_rainy",
                        x = 0.82,
                        y = 0.16,
                        widthRatio = 0.24,
                        rotationDeg = -4.0,
                        zIndex = 1
                    )
                )
            )
        )
    }
}

object WordCounter {
    fun countCJKAndWords(text: String): Int {
        if (text.isBlank()) return 0
        var count = 0
        var inWord = false
        for (cp in text.codePoints().toArray()) {
            if (isCJK(cp)) {
                if (inWord) {
                    count += 1
                    inWord = false
                }
                count += 1
            } else if (Character.isLetterOrDigit(cp) || (inWord && isWordConnector(cp))) {
                inWord = true
            } else {
                if (inWord) {
                    count += 1
                    inWord = false
                }
            }
        }
        if (inWord) count += 1
        return count
    }

    private fun isWordConnector(cp: Int): Boolean =
        cp == '\''.code || cp == '’'.code || cp == '-'.code

    private fun isCJK(cp: Int): Boolean =
        cp in 0x4E00..0x9FFF ||
            cp in 0x3400..0x4DBF ||
            cp in 0x3040..0x30FF ||
            cp in 0xAC00..0xD7AF
}
