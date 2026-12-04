import Foundation
import SwiftUI

#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
@Observable
final class EditorPenguinNoteService {
    static let optInKey = "peel.ai.penguinNote.enabled"
    static let legacyOptInKey = "peel.ai.penguinNoteEnabled"

    var isOptedIn: Bool {
        get {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: Self.optInKey) != nil {
                return defaults.bool(forKey: Self.optInKey)
            }
            return defaults.bool(forKey: Self.legacyOptInKey)
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue, forKey: Self.optInKey)
            defaults.set(newValue, forKey: Self.legacyOptInKey)
        }
    }

    private(set) var noteText: String?
    private(set) var isGenerating = false

    /// Strictly on-device Apple Intelligence availability check; hidden when unavailable.
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    func generateNoteIfEnabled(entryText: String, moodKey: String, languageCode: String) async {
        guard Self.isAvailable, isOptedIn else { return }
        let trimmed = entryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            isGenerating = true
            defer { isGenerating = false }
            do {
                let session = LanguageModelSession(
                    instructions: "You are a gentle, cozy little penguin companion in a private paper journal. Reply in the same language as the user's entry (\(languageCode)) with 1 short, warm, non-judgmental sentence (under 25 words). Never give medical advice."
                )
                let snippet = String(trimmed.prefix(500))
                let response = try await session.respond(
                    to: "Mood: \(moodKey)\nJournal entry:\n\(snippet)"
                )
                let output = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !output.isEmpty {
                    noteText = output
                }
            } catch {
                noteText = nil
            }
        }
        #endif
    }

    func clear() {
        noteText = nil
    }
}
