import EphyraCore
import SwiftUI

/// In the order the library lists them.
enum LibrarySection: CaseIterable {
    case playlists, artists, albums, songs, genres

    var title: LocalizedStringKey {
        switch self {
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .genres: "Genres"
        }
    }

    var systemImage: String {
        switch self {
        case .playlists: "music.note.list"
        case .artists: symbol("music.microphone", or: "music.mic")
        case .albums: "square.stack"
        case .songs: "music.note"
        case .genres: "guitars"
        }
    }
}

/// Everything on the server, by kind, with the pins above and the latest albums below.
struct LibraryView: View {
    private let repository: any MusicRepository
    @Binding private var path: NavigationPath
    @State private var recent: Pager<Album>
    @Environment(Pins.self) private var pins

    init(repository: any MusicRepository, path: Binding<NavigationPath>) {
        self.repository = repository
        _path = path
        _recent = State(initialValue: Self.recentAlbums(repository))
    }

    private static func recentAlbums(_ repository: any MusicRepository) -> Pager<Album> {
        Pager { _ in Page(items: try await repository.recentlyAddedAlbums(limit: 60), nextOffset: nil) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if !pins.items.isEmpty {
                        PinnedGrid(items: pins.items)
                            // A little wider than the list below, for larger covers.
                            .padding(.horizontal, -4)
                            .padding(.top, 8)
                            .padding(.bottom, 10)
                    }
                    VStack(spacing: 0) {
                        ForEach(LibrarySection.allCases, id: \.self) { row($0) }
                    }
                    if !recent.items.isEmpty {
                        Text("Recently Added")
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 12)
                        CardGrid(items: recent.items.map(HomeItem.album))
                    }
                    PagerFooter(pager: recent)
                }
                .padding(.horizontal, 20)
                .padding(.bottom)
            }
            .scrollingMovesTabBar()
            .navigationTitle("Library")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { AccountsToolbar() }
            .musicDestinations(repository: repository)
            .task { await pins.refresh(from: repository) }
            .refreshable {
                async let refreshedPins: Void = pins.refresh(from: repository)
                // The old albums stay until the new ones are there.
                let latest = Self.recentAlbums(repository)
                await latest.loadMore()
                if latest.failure == nil { recent = latest }
                await refreshedPins
            }
        }
    }

    private func row(_ section: LibrarySection) -> some View {
        NavigationLink(value: section) {
            HStack(spacing: 16) {
                Image(systemName: section.systemImage)
                    .font(.title2)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                HStack {
                    Text(section.title)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 52)
                // Below the text only, not the icon. In a stack of its own, or the row would make it vertical.
                .overlay(alignment: .bottom) {
                    VStack { Divider() }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
