import Foundation

public enum PhotoPolicy {
    public static let freePhotoCap = 3

    public static func canAddPhoto(existingPhotoCount: Int, isPro: Bool) -> Bool {
        isPro || existingPhotoCount < freePhotoCap
    }
}

public enum PromptPolicy {
    public static let freePromptCount = 4

    public static func isLocked(index: Int, isPro: Bool) -> Bool {
        !isPro && index >= freePromptCount
    }
}

public enum PaperPolicy {
    public static let freeThemeID = "paper_cream_default"
    public static let freeThemeIDs: Set<String> = [
        "paper_cream_default",
        "paper_oat_ruled",
        "paper_blush_floral",
        "paper_glacier_lined"
    ]

    public static func isLocked(themeID: String, isPro: Bool) -> Bool {
        !isPro && !freeThemeIDs.contains(themeID)
    }
}

public enum FontPolicy {
    public static let freeFontIDs: Set<String> = ["system", "rounded", "avenir"]

    public static func isLocked(fontID: String, isPro: Bool) -> Bool {
        !isPro && !freeFontIDs.contains(fontID)
    }
}

public enum MoodStickerPolicy {
    public static let defaultOnboardingGiftStickerID = "stk_mood_happy"
    public static let freeMoodStickerIDs: Set<String> = [
        "stk_mood_calm",
        "stk_mood_happy",
        "stk_mood_sleepy",
        "stk_mood_writing",
        "stk_mood_fish",
        "stk_mood_rainy",
        "stk_mood_pancake"
    ]

    public static func isFreeMood(_ stickerID: String) -> Bool {
        freeMoodStickerIDs.contains(stickerID)
    }
}

public enum JournalContentPolicy {
    public static let minFullJournalCharacters = 10

    public static func effectiveCharacterCount(title: String, body: String) -> Int {
        (title + body).filter { !$0.isWhitespace && !$0.isNewline }.count
    }

    public static func isFullJournalEligible(
        title: String,
        body: String,
        photoCount: Int,
        freeTextBoxCount: Int
    ) -> Bool {
        effectiveCharacterCount(title: title, body: body) >= minFullJournalCharacters
            || photoCount > 0
            || freeTextBoxCount > 0
    }
}

public enum DisplayCode {
    public static func make(random: inout some RandomNumberGenerator) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let chars = (0..<6).map { _ in alphabet.randomElement(using: &random)! }
        return "PG-" + String(chars)
    }

    public static func make() -> String {
        var generator = SystemRandomNumberGenerator()
        return make(random: &generator)
    }
}
