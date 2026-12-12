import SwiftData
import SwiftUI

@main
struct PenguinJournalApp: App {
    @State private var appModel = AppModel()

    init() {
        AnalyticsService.shared.configureFirebaseIfAvailable()
        PeelTypography.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appModel)
                .modelContainer(appModel.journalContainer)
                .id(appModel.journalEpoch)
                .tint(Palette.lavender)
        }
    }
}
