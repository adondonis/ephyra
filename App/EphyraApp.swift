import EphyraCore
import EphyraPlatform
import SwiftUI

@main
struct EphyraApp: App {
    @State private var accounts = AccountManager(
        directory: .applicationSupportDirectory,
        caches: .cachesDirectory,
        tokens: KeychainTokenStore(),
        client: "Ephyra",
        device: UIDevice.current.name,
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    )

    @State private var settings = AppSettings(defaults: Self.savesSettings ? .standard : nil)

    /// The screenshots always show the defaults.
    private static var savesSettings: Bool {
        #if DEBUG
        !DemoRepository.isEnabled
        #else
        true
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(accounts)
                .environment(settings)
                .tint(Color.primary)
                .environment(\.highlight, settings.accent.color)
                .background { ThemeSetter(theme: settings.theme) }
        }
    }
}
