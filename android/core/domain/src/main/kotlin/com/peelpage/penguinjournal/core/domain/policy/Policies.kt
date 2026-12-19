package com.peelpage.penguinjournal.core.domain.policy

import kotlin.random.Random

object PhotoPolicy {
    const val FREE_PHOTO_CAP = 3
    fun canAddPhoto(existingPhotoCount: Int, isPro: Boolean): Boolean =
        isPro || existingPhotoCount < FREE_PHOTO_CAP
}

object PromptPolicy {
    const val FREE_PROMPT_COUNT = 4
    fun isLocked(index: Int, isPro: Boolean): Boolean =
        !isPro && index >= FREE_PROMPT_COUNT
}

object PaperPolicy {
    const val FREE_THEME_ID = "paper_cream_default"
    val freeThemeIDs: Set<String> = setOf(
        "paper_cream_default",
        "paper_oat_ruled",
        "paper_blush_floral",
        "paper_glacier_lined"
    )

    fun isLocked(themeID: String, isPro: Boolean): Boolean =
        !isPro && !freeThemeIDs.contains(themeID)
}

object FontPolicy {
    val freeFontIDs: Set<String> = setOf("system", "rounded", "avenir")

    fun isLocked(fontID: String, isPro: Boolean): Boolean =
        !isPro && !freeFontIDs.contains(fontID)
}

object MoodStickerPolicy {
    const val DEFAULT_ONBOARDING_GIFT_STICKER_ID = "stk_mood_happy"
    val freeMoodStickerIDs: Set<String> = setOf(
        "stk_mood_calm",
        "stk_mood_happy",
        "stk_mood_sleepy",
        "stk_mood_writing",
        "stk_mood_fish",
        "stk_mood_rainy",
        "stk_mood_pancake"
    )

    fun isFreeMood(stickerID: String): Boolean = freeMoodStickerIDs.contains(stickerID)
}

object JournalContentPolicy {
    const val MIN_FULL_JOURNAL_CHARACTERS = 10

    fun effectiveCharacterCount(title: String, body: String): Int =
        (title + body).count { !it.isWhitespace() }

    fun isFullJournalEligible(
        title: String,
        body: String,
        photoCount: Int,
        freeTextBoxCount: Int
    ): Boolean =
        effectiveCharacterCount(title, body) >= MIN_FULL_JOURNAL_CHARACTERS ||
            photoCount > 0 ||
            freeTextBoxCount > 0
}

object DisplayCode {
    private const val ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

    fun make(random: Random = Random.Default): String {
        val suffix = buildString(6) {
            repeat(6) {
                append(ALPHABET[random.nextInt(ALPHABET.length)])
            }
        }
        return "PG-$suffix"
    }
}
