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
