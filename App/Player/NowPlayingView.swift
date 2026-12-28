import EphyraCore
import SwiftUI

/// The full player. `PlayerTransition` moves it on and off the screen.
struct NowPlayingView: View {
    let repository: any MusicRepository
    let lyrics: SongLyrics

    private struct LyricsRequest: Equatable {
        let track: ItemID?
        let isOpen: Bool
    }

    private enum Page { case cover, lyrics, queue }

    private static let margin: CGFloat = 32

    @Environment(Player.self) private var player
    @Environment(Favorites.self) private var favorites
    @Environment(ArtworkSource.self) private var artworkSource
    @Environment(PlayerTransition.self) private var transition
    @Environment(\.openPage) private var openPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var page = Page.cover
    @State private var details: TrackDetails?
    /// Keeps details that arrive late from undoing a tap on the star.
    @State private var changedFavorite: ItemID?
    @State private var background: Color?

    var body: some View {
        let track = player.current
        Group {
            if verticalSizeClass == .compact {
                VStack(spacing: 0) {
                    closeHandle
                    HStack(spacing: 32) {
                        ZStack {
                            if page == .cover {
                                cover
                                    .fadesInWithPlayer()
                                    .transition(rise)
                            }
                            lists
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        VStack(spacing: 16) {
                            titleRow(isLarge: true)
                            controls
                        }
                        .fadesInWithPlayer()
                        .frame(maxWidth: 480)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    closeHandle
                    header
                    ZStack {
                        lists
                            .padding(.horizontal, Self.margin)
                    }
                    .frame(maxWidth: .infinity, maxHeight: page == .cover ? 0 : .infinity)
                    .clipped()
                    // Leaves room for the blur around the lyrics.
                    .padding(.horizontal, -Self.margin)
                    .fadesInWithPlayer()
                    controls
                        .fadesInWithPlayer()
                }
                .frame(maxWidth: 560)
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named(PlayerSpace.full))
        .background {
            let color = background ?? track?.artwork.flatMap(artworkSource.cachedBackground) ?? Color(white: 0.15)
            LinearGradient(colors: [color.mix(with: .black, by: 0.4), color], startPoint: .top, endPoint: .bottom)
                // Past every edge of the screen, also when a swipe overshoots. The card cuts it to shape.
                .padding(.horizontal, -100)
                .padding(.vertical, -200)
        }
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .accessibilityAddTraits(transition.isOpen ? .isModal : [])
        .accessibilityAction(.escape) { transition.close() }
        .task(id: track?.artwork) {
            let color: Color? = if let artwork = track?.artwork { await artworkSource.background(for: artwork) } else { nil }
            if !Task.isCancelled { withAnimation(Motion.tap) { background = color } }
        }
        // Only for songs that are looked at, because this may ask services on the internet.
        .task(id: LyricsRequest(track: track?.id, isOpen: transition.isOpen)) {
            lyrics.prepare(for: track)
            if transition.isOpen, let track { await lyrics.load(for: track) }
        }
        .onChange(of: lyrics.isMissing) { _, isMissing in
            if isMissing, page == .lyrics { show(.cover) }
        }
        .task(id: track?.id) {
            details = nil
            changedFavorite = nil
            guard let id = track?.id, let loaded = try? await repository.details(ofTrack: id), !Task.isCancelled
            else { return }
            details = loaded
            if changedFavorite != id { favorites.show(loaded.isFavorite, for: id) }
        }
    }

    private var closeHandle: some View {
        Button { transition.close() } label: {
            Capsule()
                .fill(.white.opacity(0.4))
                .frame(width: 60, height: 5)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dragsPlayer()
        .fadesInWithPlayer()
        .accessibilityLabel("Close")
    }

    private var cover: some View {
        ArtworkView(artwork: player.current?.artwork, pixels: 1000, cornerRadius: page == .cover ? 12 : 8)
            .shadow(color: .black.opacity(0.35), radius: page == .cover ? 20 : 0, y: page == .cover ? 10 : 0)
            .dragsPlayer()
    }

    /// The artwork above the title, or small beside it. The artwork moves from one place to the other. The title
    /// hides meanwhile, and reappears in its new place.
    private var header: some View {
        let isLarge = page == .cover
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            cover
                .playerCover()
                .frame(maxWidth: isLarge ? .infinity : 72, maxHeight: isLarge ? .infinity : 72)
                // In front of the title while it moves.
                .zIndex(1)
            // Two separate views, so that neither moves.
            if isLarge {
                titleRow(isLarge: true)
                    .fadesInWithPlayer()
                    .transition(hideAndReappear)
            } else {
                titleRow(isLarge: false)
                    .fadesInWithPlayer()
                    .transition(hideAndReappear)
            }
        }
        .padding(.top, isLarge ? 16 : 0)
        .padding(.bottom, isLarge ? 24 : 0)
    }

    @ViewBuilder private var lists: some View {
        if page == .lyrics {
            LyricsView(song: lyrics)
                .transition(rise)
        }
        if page == .queue {
            QueueList()
                .transition(rise)
        }
    }

    /// Slides and fades in from below, and leaves the same way.
    private var rise: AnyTransition {
        reduceMotion ? .opacity.animation(Motion.detail) : .offset(y: 120).combined(with: .opacity)
    }

    private var hideAndReappear: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(Motion.reappear), removal: .opacity.animation(Motion.hide)
        )
    }

    // MARK: Title

    private func titleRow(isLarge: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                ScrollingText(text: player.current?.title ?? "")
                    .font(isLarge ? .title3.weight(.semibold) : .headline)
                if let failure = player.failure, let message = errorMessage(for: failure) {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .lineLimit(2)
                } else if let artist = player.current?.artist {
                    ScrollingText(text: artist)
                        .font(isLarge ? .title3 : .callout)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            favoriteButton
            Menu("More", systemImage: "ellipsis") {
                if let album = player.current?.album {
                    Button("Go to Album", systemImage: "square.stack") {
                        transition.close()
                        openPage(HomeItem.album(album))
                    }
                }
            }
            .frame(width: 44, height: 44)
            .disabled(player.current?.albumID == nil)
        }
        .font(.title2)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .dragsPlayer()
    }

    private var favoriteButton: some View {
        let isFavorite = player.current?.isFavorite == true
        return Button("Favorite", systemImage: isFavorite ? "star.fill" : "star") {
            guard let id = player.current?.id else { return }
            changedFavorite = id
            favorites.set(!isFavorite, for: id)
        }
        .contentTransition(.symbolEffect(.replace))
        .animation(Motion.detail, value: isFavorite)
        .buttonStyle(PressableStyle(scale: 0.85))
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .accessibilityAddTraits(isFavorite ? .isSelected : [])
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: verticalSizeClass == .compact ? 12 : 28) {
            PositionSlider(bitrate: details?.bitrate)
            HStack {
                Spacer()
                Button("Previous", systemImage: "backward.fill", action: player.previous)
                    .font(.system(size: 32))
                Spacer()
                PlayPauseButton()
                    .font(.system(size: 48))
                    .frame(width: 64, height: 56)
                Spacer()
                Button("Next", systemImage: "forward.fill", action: player.next)
                    .font(.system(size: 32))
                    .disabled(player.queue?.hasNext != true)
                Spacer()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(PressableStyle(scale: 0.85))
            if verticalSizeClass != .compact {
                HStack(spacing: 12) {
                    Image(systemName: "speaker.fill")
                    // Only while on screen, because the system hides its own volume display for it.
                    ZStack {
                        if transition.isCovering { VolumeSlider() }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    Image(systemName: "speaker.wave.3.fill")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                PlayerToggle(
                    title: "Lyrics", systemImage: page == .lyrics ? "quote.bubble.fill" : "quote.bubble",
                    isOn: page == .lyrics
                ) { show(.lyrics) }
                    .disabled(lyrics.isMissing)
                Spacer()
                RoutePicker()
                    .frame(width: 44, height: 36)
                Spacer()
                PlayerToggle(title: "Queue", systemImage: "list.bullet", isOn: page == .queue) { show(.queue) }
                Spacer()
            }
            .font(.title2)
        }
    }

    /// Choosing the page on screen goes back to the artwork.
    private func show(_ new: Page) {
        withAnimation(reduceMotion ? nil : Motion.tap) { page = page == new ? .cover : new }
    }
}
