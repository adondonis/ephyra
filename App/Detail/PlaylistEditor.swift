import EphyraCore
import PhotosUI
import SwiftUI

/// Changes the name, cover and access of a playlist.
struct PlaylistEditor: View {
    private let playlist: Playlist
    private let options: PlaylistOptions
    private let repository: any MusicRepository

    @State private var name: String
    @State private var isPublic: Bool
    @State private var photo: PhotosPickerItem?
    /// Square, once the photo has loaded.
    @State private var cover: UIImage?
    @State private var isLoadingPhoto = false
    @State private var isSaving = false
    @State private var failure: String?

    @Environment(EditedPlaylists.self) private var edited
    @Environment(Pins.self) private var pins
    @Environment(RecentSearches.self) private var recentSearches
    @Environment(Downloads.self) private var downloads
    @Environment(\.dismiss) private var dismiss

    init(playlist: Playlist, options: PlaylistOptions, repository: any MusicRepository) {
        self.playlist = playlist
        self.options = options
        self.repository = repository
        _name = State(initialValue: playlist.title)
        _isPublic = State(initialValue: options.isPublic)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var hasChanges: Bool {
        trimmedName != playlist.title || isPublic != options.isPublic || cover != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    coverPicker
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } footer: {
                    if !options.canChangeArtwork {
                        Text("Jellyfin only lets administrators of the server change covers.")
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                    }
                }
                Section("Name") {
                    TextField("Name", text: $name)
                }
                Section {
                    Picker("Access", selection: $isPublic) {
                        Text("Private").tag(false)
                        Text("Public").tag(true)
                    }
                } footer: {
                    Text(
                        isPublic
                            ? "Everyone with an account on this server can see and play this playlist."
                            : "Only you and people you shared this playlist with can see it."
                    )
                }
            }
            .disabled(isSaving)
            .navigationTitle("Edit Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", systemImage: "checkmark", action: save)
                            .disabled(trimmedName.isEmpty || isLoadingPhoto || !hasChanges)
                    }
                }
            }
            .task(id: photo) { await loadPhoto() }
            .alert(
                "Could Not Edit Playlist", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }
            ) {} message: {
                Text(failure ?? "")
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private var coverPicker: some View {
        VStack(spacing: 16) {
            ArtworkView(artwork: playlist.artwork, cornerRadius: 10)
                .overlay {
                    if let cover {
                        Image(uiImage: cover)
                            .resizable()
                            .clipShape(.rect(cornerRadius: 10))
                            .accessibilityHidden(true)
                    }
                }
                .overlay {
                    if isLoadingPhoto { ProgressView() }
                }
                .frame(width: 180)
            if options.canChangeArtwork {
                PhotosPicker("Change Cover", selection: $photo, matching: .images)
                    // Otherwise a tap anywhere in the row counts.
                    .buttonStyle(.borderless)
            }
        }
    }

    private func loadPhoto() async {
        guard let photo else { return }
        isLoadingPhoto = true
        let image = try? await photo.loadTransferable(type: Data.self).flatMap(UIImage.init)
        // Another photo may have been chosen in the meantime.
        guard !Task.isCancelled else { return }
        isLoadingPhoto = false
        if let image {
            cover = image.square(pixels: 1000)
        } else {
            failure = String(localized: "This photo could not be opened.")
        }
    }

    private func save() {
        let name = trimmedName
        isSaving = true
        Task {
            do {
                if name != playlist.title || isPublic != options.isPublic {
                    try await repository.updatePlaylist(playlist.id, name: name, isPublic: isPublic)
                }
                if let jpeg = cover?.jpegData(compressionQuality: 0.9) {
                    try await repository.setArtwork(jpeg, ofPlaylist: playlist.id)
                }
                await show(name)
                dismiss()
            } catch {
                failure = errorMessage(for: error) ?? ""
            }
            isSaving = false
        }
    }

    /// Brings the change to everywhere that shows the playlist.
    private func show(_ name: String) async {
        var latest = playlist
        // A new cover has a new tag, which only the server knows.
        if case .playlist(let found)? = try? await repository.items([playlist.id]).first { latest = found }
        latest.title = name
        edited.add(latest)
        pins.update(.playlist(latest))
        recentSearches.update(.playlist(latest))
        downloads.update(latest)
    }
}

private extension UIImage {
    /// The middle of the image, upright.
    func square(pixels: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = pixels / max(min(size.width, size.height), 1)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: pixels, height: pixels), format: format).image { _ in
            draw(in: CGRect(
                x: (pixels - drawn.width) / 2, y: (pixels - drawn.height) / 2, width: drawn.width, height: drawn.height
            ))
        }
    }
}
