import EphyraCore
import SwiftUI

/// The button for the account list, in the top corner.
struct AccountsToolbar: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            AccountsButton()
        }
        // The picture is the button's whole shape.
        .sharedBackgroundVisibility(.hidden)
    }
}

/// Opens the account list. Shows the profile picture, or the user's initial without one.
private struct AccountsButton: View {
    @Environment(AccountManager.self) private var accounts
    /// Missing while signed out.
    @Environment(ArtworkSource.self) private var images: ArtworkSource?
    @State private var isPresented = false
    @State private var loaded: UIImage?

    var body: some View {
        let url = accounts.profileImageURL
        Button {
            isPresented = true
        } label: {
            ZStack {
                if let url, let image = loaded ?? images?.cachedImage(at: url) {
                    Image(uiImage: image)
                        .renderingMode(.original)
                        .resizable()
                        .scaledToFill()
                } else {
                    Circle().fill(.quaternary)
                    Text(accounts.activeAccount?.initial ?? "")
                        .font(.headline)
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(.circle)
            .animation(Motion.detail, value: loaded == nil)
            .contentShape(.circle)
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel("Accounts")
        .task(id: url) {
            guard let url else { return loaded = nil }
            // Keeps the old picture until the new one is there.
            if let image = await images?.image(at: url), !Task.isCancelled { loaded = image }
        }
        .sheet(isPresented: $isPresented) {
            AccountsView()
        }
    }
}

extension Account {
    var initial: String {
        username.prefix(1).uppercased()
    }
}
