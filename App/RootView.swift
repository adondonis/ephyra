import EphyraCore
import SwiftUI

struct RootView: View {
    @Environment(AccountManager.self) private var accounts

    var body: some View {
        #if DEBUG
        if DemoRepository.isEnabled {
            HomeView(repository: DemoRepository(), cacheDirectory: .temporaryDirectory.appending(path: "Demo")) {}
        } else {
            content
        }
        #else
        content
        #endif
    }

    @ViewBuilder private var content: some View {
        if let session = accounts.session {
            // A new identity per account, so nothing from the previous one stays on screen.
            HomeView(repository: session, cacheDirectory: accounts.cacheDirectory(for: session.account.id)) {
                accounts.sessionExpired(session)
            }
            .id(session.account.id)
        } else if let account = accounts.activeAccount {
            NavigationStack {
                SignInView(server: account.server, serverName: account.server.displayName, username: account.username)
                    .toolbar { AccountsButton() }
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
