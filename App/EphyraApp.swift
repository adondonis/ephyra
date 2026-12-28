import EphyraCore
import SwiftUI

@main
struct EphyraApp: App {
    private let model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model.accounts)
                .environment(model.settings)
                .tint(Color.primary)
                .environment(\.highlight, model.settings.accent.color)
                .background { ThemeSetter(theme: model.settings.theme) }
                // From the widgets, when they were built without App Intents.
                .onOpenURL { url in
                    guard let action = WidgetAction(url: url) else { return }
                    Task { try? await model.perform(action) }
                }
        }
    }
}
