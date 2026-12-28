import EphyraCore
import SwiftUI

struct RootView: View {
    @Environment(AccountManager.self) private var accounts
    @Environment(AppSettings.self) private var settings

    var body: some View {
        #if DEBUG
        if DemoRepository.isEnabled {
            SignedInView(
                repository: DemoRepository(), settings: settings,
                cacheDirectory: .temporaryDirectory.appending(path: "Demo"),
                dataDirectory: .temporaryDirectory.appending(path: "DemoData"),
                findsLyricsOnline: false, downloader: DemoDownloader()
            ) {}
        } else {
            animatedContent
        }
        #else
        animatedContent
        #endif
    }

    /// Fades between accounts and signing in.
    private var animatedContent: some View {
        ZStack { content }
            .animation(Motion.tap, value: accounts.session?.account.id)
            .animation(Motion.tap, value: accounts.activeAccount?.id)
    }

    @ViewBuilder private var content: some View {
        if let session = accounts.session {
            // A new identity per account, so nothing from the previous one stays on screen.
            SignedInView(
                repository: session, settings: settings,
                cacheDirectory: accounts.cacheDirectory(for: session.account.id),
                dataDirectory: accounts.dataDirectory(for: session.account.id)
            ) {
                accounts.sessionExpired(session)
            }
            .id(session.account.id)
        } else if let account = accounts.activeAccount {
            NavigationStack {
                SignInView(server: account.server, serverName: account.server.displayName, username: account.username)
                    .toolbar { SettingsToolbar() }
            }
            .id(account.id)
        } else {
            NavigationStack {
                ServerAddressView()
            }
        }
    }
}

extension ServerAddress {
    /// The address without `https://`.
    var displayName: String {
        String(url.absoluteString.dropFirst("https://".count))
    }
}
