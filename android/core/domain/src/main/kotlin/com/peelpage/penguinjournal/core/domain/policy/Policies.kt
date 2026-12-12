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
