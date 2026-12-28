import Foundation
import Observation

public enum AppTheme: String, CaseIterable, Sendable {
    case system, light, dark
}

public enum AccentChoice: String, CaseIterable, Sendable {
    case blue, indigo, purple, pink, red, orange, green, teal
}

/// What someone chose in Settings. The same for all accounts, and saved at once.
@MainActor @Observable
public final class AppSettings {
    // MARK: Audio quality

    public var wifiQuality: StreamingQuality { didSet { save(wifiQuality.rawValue, "wifiQuality") } }
    public var cellularQuality: StreamingQuality { didSet { save(cellularQuality.rawValue, "cellularQuality") } }
    public var allowsCellular: Bool { didSet { save(allowsCellular, "allowsCellular") } }

    // MARK: Downloads

    public var downloadQuality: StreamingQuality { didSet { save(downloadQuality.rawValue, "downloadQuality") } }
    public var downloadsOverCellular: Bool { didSet { save(downloadsOverCellular, "downloadsOverCellular") } }
    /// Whether to play the downloaded file of a song even if it could be streamed.
    public var prefersDownloads: Bool { didSet { save(prefersDownloads, "prefersDownloads") } }
    /// Whether downloaded playlists follow the ones on the server.
    public var updatesDownloadedPlaylists: Bool {
        didSet { save(updatesDownloadedPlaylists, "updatesDownloadedPlaylists") }
    }

    // MARK: Playback

    /// Whether autoplay is on when the app starts.
    public var autoplay: Bool { didSet { save(autoplay, "autoplay") } }
    public var levelsVolume: Bool { didSet { save(levelsVolume, "levelsVolume") } }

    // MARK: Lyrics

    public var usesOnlineLyrics: Bool { didSet { save(usesOnlineLyrics, "usesOnlineLyrics") } }
    /// Kept while online lyrics are off as a whole.
    public var disabledLyricsServices: Set<LyricsSource> {
        didSet { save(disabledLyricsServices.map(\.name), "disabledLyricsServices") }
    }
    /// Whether the server's own lyrics are good enough, however plain they are.
    public var prefersServerLyrics: Bool { didSet { save(prefersServerLyrics, "prefersServerLyrics") } }
    public var blursLyrics: Bool { didSet { save(blursLyrics, "blursLyrics") } }
    /// Whether the screen stays on while lyrics are open and music plays.
    public var lyricsKeepScreenOn: Bool { didSet { save(lyricsKeepScreenOn, "lyricsKeepScreenOn") } }

    // MARK: Privacy

    /// Whether the server hears what is played, for its play counts and history.
    public var reportsPlays: Bool { didSet { save(reportsPlays, "reportsPlays") } }

    // MARK: Appearance

    public var theme: AppTheme { didSet { save(theme.rawValue, "theme") } }
    public var accent: AccentChoice { didSet { save(accent.rawValue, "accent") } }
    public var hiddenHomeSections: Set<HomeSection> {
        didSet { save(hiddenHomeSections.map(\.rawValue), "hiddenHomeSections") }
    }

    // Chosen on the pages themselves.
    public var playlistOrder: PlaylistOrder { didSet { save(playlistOrder.rawValue, "playlistOrder") } }
    public var albumOrder: AlbumOrder { didSet { save(albumOrder.rawValue, "albumOrder") } }
    public var songOrder: SongOrder { didSet { save(songOrder.rawValue, "songOrder") } }

    /// By the ID of the playlist. Only those that are not in their own order.
    private var trackOrders: [String: String] { didSet { save(trackOrders, "trackOrders") } }

    public func trackOrder(of playlist: ItemID) -> TrackOrder {
        trackOrders[playlist.itemID].flatMap(TrackOrder.init) ?? .playlist
    }

    public func setTrackOrder(_ order: TrackOrder, of playlist: ItemID) {
        trackOrders[playlist.itemID] = order == .playlist ? nil : order.rawValue
    }

    private let defaults: UserDefaults?

    /// - Parameter defaults: Where to save. Nil keeps everything in memory only.
    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        func value<Value>(_ name: String, or other: Value) -> Value {
            defaults?.object(forKey: Self.key(name)) as? Value ?? other
        }
        // A choice that a later version removes falls back to the default.
        wifiQuality = StreamingQuality(rawValue: value("wifiQuality", or: 0)) ?? .original
        cellularQuality = StreamingQuality(rawValue: value("cellularQuality", or: 0)) ?? .original
        allowsCellular = value("allowsCellular", or: true)
        downloadQuality = StreamingQuality(rawValue: value("downloadQuality", or: 0)) ?? .original
        downloadsOverCellular = value("downloadsOverCellular", or: false)
        prefersDownloads = value("prefersDownloads", or: false)
        updatesDownloadedPlaylists = value("updatesDownloadedPlaylists", or: true)
        autoplay = value("autoplay", or: false)
        levelsVolume = value("levelsVolume", or: false)
        usesOnlineLyrics = value("usesOnlineLyrics", or: true)
        let disabled: [String] = value("disabledLyricsServices", or: [])
        disabledLyricsServices = Set(LyricsSource.online.filter { disabled.contains($0.name) })
        prefersServerLyrics = value("prefersServerLyrics", or: false)
        blursLyrics = value("blursLyrics", or: true)
        lyricsKeepScreenOn = value("lyricsKeepScreenOn", or: true)
        reportsPlays = value("reportsPlays", or: true)
        theme = AppTheme(rawValue: value("theme", or: "")) ?? .system
        accent = AccentChoice(rawValue: value("accent", or: "")) ?? .blue
        playlistOrder = PlaylistOrder(rawValue: value("playlistOrder", or: "")) ?? .name
        albumOrder = AlbumOrder(rawValue: value("albumOrder", or: "")) ?? .title
        songOrder = SongOrder(rawValue: value("songOrder", or: "")) ?? .title
        trackOrders = value("trackOrders", or: [:])
        let hidden: [String] = value("hiddenHomeSections", or: [])
        hiddenHomeSections = Set(hidden.compactMap(HomeSection.init))
    }

    private static func key(_ name: String) -> String { "settings.\(name)" }

    private func save(_ value: Any, _ name: String) {
        defaults?.set(value, forKey: Self.key(name))
    }

    /// The online services that may be asked.
    var lyricsServices: Set<LyricsSource> {
        usesOnlineLyrics ? Set(LyricsSource.online).subtracting(disabledLyricsServices) : []
    }

    /// In the order Home shows them. Never empty.
    public var homeSections: [HomeSection] {
        let shown = HomeSection.allCases.filter { !hiddenHomeSections.contains($0) }
        return shown.isEmpty ? HomeSection.allCases : shown
    }
}
