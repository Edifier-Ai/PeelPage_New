import Foundation
import PenguinCore
import SwiftData

@MainActor
@Observable
final class PenguinStore {
    var state: PenguinState
    private unowned let commerce: CommerceService
    @ObservationIgnored private static let migratedKey = "peel.penguin.migratedV1"

    init(commerce: CommerceService) {
        self.commerce = commerce
        self.state = PenguinState.decodeJSON(commerce.profile.penguinStateJSON)
        migrateLegacyUserDefaultsIfNeeded()
    }

    func save() {
        let json = state.encodeJSON()
        commerce.profile.penguinStateJSON = json
        try? commerce.context.save()
        commerce.snapshot += 1
        if commerce.remote != nil {
            Task { [commerce] in
                await commerce.savePenguinStateRemote(json)
            }
        }
    }

    func reloadFromProfile() {
        let decoded = PenguinState.decodeJSON(commerce.profile.penguinStateJSON)
        if decoded != state {
            state = decoded
        }
    }

    private func migrateLegacyUserDefaultsIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.migratedKey) else { return }
        let fedDays = UserDefaults.standard.stringArray(forKey: "peel.penguin.fedDays") ?? []
        let legacyOutfit = UserDefaults.standard.string(forKey: "peel.penguin.outfit") ?? ""
        var changed = false

        if !fedDays.isEmpty && state.fedLog.isEmpty && state.legacyMeals == 0 {
            let uniqueSorted = Array(Set(fedDays)).sorted()
            state.fedLog = uniqueSorted
            state.legacyMeals = uniqueSorted.count
            changed = true
        }

        if !legacyOutfit.isEmpty && legacyOutfit != "classic" && state.outfit.isEmpty {
            switch legacyOutfit {
            case "scarf":
                state.outfit[PenguinOutfitSlot.neck.rawValue] = "legacy_scarf"
                changed = true
            case "bow":
                state.outfit[PenguinOutfitSlot.head.rawValue] = "legacy_bow"
                changed = true
            case "star":
                state.outfit[PenguinOutfitSlot.aura.rawValue] = "legacy_star"
                changed = true
            default:
                break
            }
        }

        UserDefaults.standard.set(true, forKey: Self.migratedKey)
        if changed {
            commerce.profile.penguinStateJSON = state.encodeJSON()
            try? commerce.context.save()
        }
    }
}
