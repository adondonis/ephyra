import EphyraCore
import EphyraPlatform
import UIKit

/// What both the views and the buttons of the widgets need.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let accounts = AccountManager(
        directory: .applicationSupportDirectory,
        caches: .cachesDirectory,
        tokens: KeychainTokenStore(),
        client: "Ephyra",
        device: UIDevice.current.name,
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    )
    let settings = AppSettings(defaults: savesSettings ? .standard : nil)

    /// Of the last account that was used.
    private var services: AccountServices?

    /// The screenshots always show the defaults.
    private static var savesSettings: Bool {
        #if DEBUG
        !DemoRepository.isEnabled
        #else
        true
        #endif
    }

    /// The same ones for as long as the account stays in use.
    func services(for session: JellyfinSession) -> AccountServices {
        let account = session.account.id
        if let services, services.account == account { return services }
        let new = AccountServices(
            account: account, repository: session, settings: settings,
            cacheDirectory: accounts.cacheDirectory(for: account), dataDirectory: accounts.dataDirectory(for: account)
        )
        services = new
        return new
    }

    #if DEBUG
    private(set) lazy var demo = AccountServices(
        account: Account.ID(serverID: "demo", userID: "demo"), repository: DemoRepository(), settings: settings,
        cacheDirectory: .temporaryDirectory.appending(path: "Demo"),
        dataDirectory: .temporaryDirectory.appending(path: "DemoData"), downloader: DemoDownloader()
    )
    #endif

    /// For when the account is no longer on screen.
    func stop(_ stopped: AccountServices) {
        // Another account may have started already.
        stopped.widgets.isReplaced = services != nil && services !== stopped
        stopped.stop()
        if services === stopped { services = nil }
        if accounts.session == nil { stopped.widgets.clear() }
    }

    func sessionExpired(_ session: JellyfinSession) {
        accounts.sessionExpired(session)
        // They would go on with the old token. If they are on screen, the view stops them.
        if accounts.session == nil { services = nil }
    }

    func perform(_ action: WidgetAction) async throws {
        #if DEBUG
        if DemoRepository.isEnabled { return try await demo.perform(action) }
        #endif
        guard let session = accounts.session else { return }
        let services = services(for: session)
        services.start()
        do {
            try await services.perform(action)
        } catch JellyfinError.unauthorized {
            sessionExpired(session)
        }
    }
}
