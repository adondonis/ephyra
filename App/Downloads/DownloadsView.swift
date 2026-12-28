import SwiftUI

/// A place for music that is kept on the device. Downloading itself does not exist yet.
struct DownloadsView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "No Downloads", systemImage: "arrow.down.circle",
                description: Text("Downloading music to listen offline is not available yet.")
            )
            .navigationTitle("Downloads")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { AccountsToolbar() }
        }
    }
}
