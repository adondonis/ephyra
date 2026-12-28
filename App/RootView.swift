import EphyraCore
import SwiftUI

struct RootView: View {
    @Environment(AccountManager.self) private var accounts

    var body: some View {
        #if DEBUG
        if DemoRepository.isEnabled {
            SignedInView(services: AppModel.shared.demo, findsLyricsOnline: false) {}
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
            let services = AppModel.shared.services(for: session)
            SignedInView(services: services) { AppModel.shared.sessionExpired(session) }
                // A new identity per account, so nothing from the previous one stays on screen.
                .id(ObjectIdentifier(services))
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
