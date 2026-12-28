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
    /// The artwork and controls on a wide screen, and the room next to them.
    private static let columnWidth: CGFloat = 400, columnGap: CGFloat = 80

    @Environment(Player.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(Favorites.self) private var favorites
    @Environment(ArtworkSource.self) private var artworkSource
    @Environment(PlayerTransition.self) private var transition
    @Environment(\.openPage) private var openPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var page = Page.cover
    /// An iPad on its side: lists open next to the artwork instead of below it.
    @State private var isWide = false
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
                                    .scaleEffect(coverScale)
                                    .animation(reduceMotion ? nil : Motion.swipe, value: coverScale)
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
            } else if isWide {
                wideLayout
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
        // Goes by the window, which does not always fill the screen.
        .onGeometryChange(for: Bool.self) { $0.size.width >= 900 && $0.size.width > $0.size.height } action: {
            isWide = $0
        }
        .coordinateSpace(.named(PlayerSpace.full))
        .background {
            let color = background ?? track?.artwork.flatMap(artworkSource.cachedBackground) ?? Color(white: 0.15)
            LinearGradient(colors: [color.mix(with: .black, by: 0.4), color], startPoint: .top, endPoint: .bottom)
                // Past every edge of the screen, also when a swipe overshoots. The card cuts it to shape.
                .padding(.horizontal, -100)
                .padding(.vertical, -200)
                // Between the controls too, which keep their own gestures.
                .dragsPlayer()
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
        // Following along takes no taps, so the screen would turn off in the middle of a song.
        .keepsScreenOn(
            settings.lyricsKeepScreenOn && page == .lyrics && transition.isOpen && player.isPlaying
        )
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

    /// The artwork and controls in a column, which moves from the middle to the side to make room for a list.
    private var wideLayout: some View {
        VStack(spacing: 0) {
            closeHandle
            ZStack {
                // Leaves enough height for a cover as wide as the controls on an 11-inch iPad.
                VStack(spacing: 24) {
                    cover
                        .playerCover(scale: coverScale)
                        .frame(maxHeight: .infinity)
                    VStack(spacing: 16) {
                        titleRow(isLarge: true)
                        PositionSlider(bitrate: details.flatMap(player.bitrate))
                    }
                    .fadesInWithPlayer()
                    HStack(spacing: 0) {
                        ShuffleButton()
                        transportButtons
                        RepeatButton()
                    }
                    .fadesInWithPlayer()
                    volume
                        .fadesInWithPlayer()
                }
                .frame(width: Self.columnWidth)
                .frame(maxWidth: .infinity, alignment: page == .cover ? .center : .leading)
                // Always has its full width, so that lines do not break differently while a list comes or goes.
                ZStack {
                    lists
                        .padding(.horizontal, Self.margin)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                // Leaves room for the blur around the lyrics.
                .padding(.leading, Self.columnWidth + Self.columnGap - Self.margin)
                .padding(.trailing, -Self.margin)
                .fadesInWithPlayer()
            }
            HStack(spacing: 32) {
                HStack(spacing: 8) {
                    RoutePicker()
                        .frame(width: 44, height: 36)
                    RouteName()
                }
                Spacer()
                lyricsButton
                queueButton
            }
            .font(.title2)
            .padding(.top, 16)
            .fadesInWithPlayer()
        }
        .padding(.horizontal, 48)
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

    /// The large artwork is smaller while the music is paused.
    private var coverScale: CGFloat { player.isPlaying ? 1 : 0.75 }

    private var cover: some View {
        let isLarge = isWide || page == .cover
        return ArtworkView(artwork: player.current?.artwork, pixels: 1000, cornerRadius: isLarge ? 12 : 8)
            .shadow(color: .black.opacity(0.35), radius: isLarge ? 20 : 0, y: isLarge ? 10 : 0)
            .contentShape(.rect)
            // Closes the lyrics or queue. The buttons for those do the same for VoiceOver, which skips the artwork.
            .gesture(TapGesture().onEnded { show(.cover) }, isEnabled: page != .cover)
            .dragsPlayer()
    }

    /// The artwork above the title, or small beside it. The artwork moves from one place to the other. The title
    /// hides meanwhile, and reappears in its new place.
    private var header: some View {
        let isLarge = page == .cover
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            cover
                .playerCover(scale: isLarge ? coverScale : 1)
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
            LyricsView(song: lyrics, isLarge: isWide)
                .transition(rise)
        }
        if page == .queue {
            QueueList(showsOnlyAutoplay: isWide)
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
                        // Not a foreground style, because the scrolling text sets its own.
                        .opacity(0.7)
                        .accessibilityHidden(true)
                        // On top, because the text could not scroll as the label of a menu.
                        .overlay {
                            Menu { pageButtons } label: {
                                Color.clear
                                    .contentShape(.rect)
                            }
                            // Otherwise a menu that opens upward is upside down.
                            .menuOrder(.fixed)
                            .disabled(!hasPages)
                            .accessibilityLabel(artist)
                            // Easier to hit than the line of text alone.
                            .padding(EdgeInsets(top: -4, leading: -8, bottom: -12, trailing: -8))
                        }
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            favoriteButton
            MoreMenu(width: 44, height: 44, reach: EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 16)) {
                if let track = player.current { moreButtons(for: track) }
            }
            .background { buttonCircle }
        }
        .font(.body)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .dragsPlayer()
    }

    @ViewBuilder private func moreButtons(for track: Track) -> some View {
        TrackMenu(track: track, isFavorite: track.isFavorite, toggleFavorite: toggleFavorite)
        Section {
            pageButtons
            if let lines = lyrics.lyrics?.lines {
                ShareLink(item: lines.filter { !$0.isPause }.map(\.text).joined(separator: "\n")) {
                    Label("Share Lyrics", systemImage: "quote.bubble")
                }
            }
        }
        // The buttons around the menu show only their icons.
        .labelStyle(.titleAndIcon)
        RemoveDownloadButton(item: .track(track))
    }

    /// Whether `pageButtons` has any.
    private var hasPages: Bool {
        player.current?.albumID != nil || details?.artist != nil || player.queue?.currentPlaylist != nil
    }

    /// The pages that belong to the song, for the menus of the artist and the "More" button.
    @ViewBuilder private var pageButtons: some View {
        if let album = player.current?.album {
            pageButton("Go to Album", name: album.title, systemImage: "square.stack", page: HomeItem.album(album))
        }
        if let artist = details?.artist {
            pageButton(
                "Go to Artist", name: artist.name, systemImage: symbol("music.microphone", or: "music.mic"), page: artist
            )
        }
        if let playlist = player.queue?.currentPlaylist {
            pageButton(
                "Go to Playlist", name: playlist.title, systemImage: "music.note.list",
                page: HomeItem.playlist(playlist)
            )
        }
    }

    private func pageButton(
        _ title: LocalizedStringKey, name: String, systemImage: String, page: any Hashable
    ) -> some View {
        Button {
            transition.close()
            openPage(page)
        } label: {
            Text(title)
            // A second text is shown smaller, below the first.
            if !name.isEmpty { Text(name) }
            Image(systemName: systemImage)
        }
    }

    private var favoriteButton: some View {
        let isFavorite = player.current?.isFavorite == true
        // Up to where the touches of the menu next to it begin.
        let reach = EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6)
        return Button(action: toggleFavorite) {
            // All of it inside the label, because a button ignores touches next to that.
            Label("Favorite", systemImage: isFavorite ? "star.fill" : "star")
                .contentTransition(.symbolEffect(.replace))
                .animation(Motion.detail, value: isFavorite)
                .frame(width: 44, height: 44)
                .padding(reach)
                .contentShape(.rect)
        }
        .buttonStyle(PressableStyle(scale: 0.85))
        .padding(EdgeInsets(
            top: -reach.top, leading: -reach.leading, bottom: -reach.bottom, trailing: -reach.trailing
        ))
        .background { buttonCircle }
        .accessibilityAddTraits(isFavorite ? .isSelected : [])
    }

    private func toggleFavorite() {
        guard let track = player.current else { return }
        changedFavorite = track.id
        favorites.set(!track.isFavorite, for: track.id)
    }

    /// Smaller than the area that reacts to a tap.
    private var buttonCircle: some View {
        Circle()
            .fill(.white.opacity(0.12))
            .padding(5)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: verticalSizeClass == .compact ? 12 : 28) {
            PositionSlider(bitrate: details.flatMap(player.bitrate))
            transportButtons
            if verticalSizeClass != .compact { volume }
            HStack {
                Spacer()
                lyricsButton
                Spacer()
                RoutePicker()
                    .frame(width: 44, height: 36)
                Spacer()
                queueButton
                Spacer()
            }
            .font(.title2)
        }
    }

    private var transportButtons: some View {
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
    }

    private var volume: some View {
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

    private var lyricsButton: some View {
        PlayerToggle(
            title: "Lyrics", systemImage: page == .lyrics ? "quote.bubble.fill" : "quote.bubble",
            isOn: page == .lyrics
        ) { show(.lyrics) }
            .disabled(lyrics.isMissing)
    }

    private var queueButton: some View {
        PlayerToggle(title: "Queue", systemImage: "list.bullet", isOn: page == .queue) { show(.queue) }
    }

    /// Choosing the page on screen goes back to the artwork.
    private func show(_ new: Page) {
        withAnimation(reduceMotion ? nil : Motion.tap) { page = page == new ? .cover : new }
    }
}
