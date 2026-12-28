import EphyraCore
import SwiftUI

/// The button for the settings, in the top corner.
struct SettingsToolbar: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            SettingsButton()
        }
        // The picture is the button's whole shape.
        .sharedBackgroundVisibility(.hidden)
    }
}

/// Opens the settings. Shows the profile picture, or the user's initial without one.
private struct SettingsButton: View {
    @Environment(AccountManager.self) private var accounts
    /// Missing while signed out.
    @Environment(ArtworkSource.self) private var images: ArtworkSource?
    @Environment(MusicLibraries.self) private var libraries: MusicLibraries?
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
        .accessibilityLabel("Settings")
        .task(id: url) {
            guard let url else { return loaded = nil }
            // Keeps the old picture until the new one is there.
            if let image = await images?.image(at: url), !Task.isCancelled { loaded = image }
        }
        .sheet(isPresented: $isPresented) {
            // Not earlier, because loading the pages again closes the settings.
            libraries?.applyChanges()
        } content: {
            SettingsView()
        }
    }
}

extension Account {
    var initial: String {
        username.prefix(1).uppercased()
    }
}
