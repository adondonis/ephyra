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

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(accounts)
        }
    }
}
