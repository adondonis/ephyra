import EphyraCore
import SwiftUI

/// Adds a song or album to one of the user's playlists.
struct PlaylistPicker: View {
    private let item: ItemID
    private let repository: any MusicRepository
    @State private var playlists: Pager<Playlist>
    @State private var isAdding = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    init(item: ItemID, repository: any MusicRepository) {
        self.item = item
        self.repository = repository
        _playlists = State(initialValue: Pager { try await repository.playlists(offset: $0, limit: 50) })
    }

    var body: some View {
        // Favorite songs are marked with a star instead.
        let shown = playlists.items.filter { !$0.isFavorites }
        NavigationStack {
            List {
                ForEach(shown) { playlist in
                    Button { add(to: playlist) } label: {
                        HStack(spacing: 12) {
                            ArtworkView(artwork: playlist.artwork, pixels: 150, cornerRadius: 5)
                                .frame(width: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.title)
                                if let count = playlist.trackCount {
                                    Text(songCount(count))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
                PagerFooter(pager: playlists)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .disabled(isAdding)
            .overlay {
                if shown.isEmpty, playlists.nextOffset == nil {
                    ContentUnavailableView("No Playlists", systemImage: "music.note.list")
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .alert(
                "Could Not Add to Playlist", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }
            ) {} message: {
                Text(failure ?? "")
            }
        }
    }

    private func add(to playlist: Playlist) {
        isAdding = true
        Task {
            do {
                try await repository.add(item, toPlaylist: playlist.id)
                dismiss()
            } catch {
                failure = errorMessage(for: error) ?? ""
            }
            isAdding = false
        }
    }
}
