import AppIntents
import WidgetKit

struct PetPenguinIntent: AppIntent {
    static var title: LocalizedStringResource = "Pet Penguin"
    static var description = IntentDescription("Give your penguin a gentle pat from the Home Screen.")

    func perform() async throws -> some IntentResult {
        _ = WidgetSnapshotStore.recordWidgetPet()
        return .result()
    }
}
