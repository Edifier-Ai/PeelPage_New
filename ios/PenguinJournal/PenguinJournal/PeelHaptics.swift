import UIKit

@MainActor
enum PeelHaptics {
    /// Synced from `AppModel` / `PenguinStore` so parameterless calls respect quiet mode globally.
    static var isQuietMode: Bool = false

    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let solidGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    private static func shouldSuppress(quietMode: Bool?) -> Bool {
        quietMode ?? isQuietMode
    }

    static func selection(quietMode: Bool? = nil) {
        guard !shouldSuppress(quietMode: quietMode) else { return }
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
    }

    static func soft(intensity: CGFloat = 0.7, quietMode: Bool? = nil) {
        guard !shouldSuppress(quietMode: quietMode) else { return }
        softGenerator.prepare()
        softGenerator.impactOccurred(intensity: min(max(intensity, 0.1), 1.0))
    }

    static func solid(intensity: CGFloat = 0.9, quietMode: Bool? = nil) {
        guard !shouldSuppress(quietMode: quietMode) else { return }
        solidGenerator.prepare()
        solidGenerator.impactOccurred(intensity: min(max(intensity, 0.1), 1.0))
    }

    static func ratchetTick(quietMode: Bool? = nil) {
        guard !shouldSuppress(quietMode: quietMode) else { return }
        rigidGenerator.prepare()
        rigidGenerator.impactOccurred(intensity: 0.45)
    }

    static func petPurr(quietMode: Bool? = nil) {
        guard !shouldSuppress(quietMode: quietMode) else { return }
        softGenerator.prepare()
        softGenerator.impactOccurred(intensity: 0.35)
    }

    static func celebrate(quietMode: Bool? = nil) {
        guard !shouldSuppress(quietMode: quietMode) else { return }
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.success)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !shouldSuppress(quietMode: quietMode) else { return }
            softGenerator.impactOccurred(intensity: 0.65)
        }
    }
}
