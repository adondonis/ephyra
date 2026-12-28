#if DEBUG
import EphyraCore
import Foundation

/// Made-up music for the screenshots that CI takes. Launch with `-demo` to use it.
struct DemoRepository: MusicRepository, PlaybackSource {
    static let isEnabled = ProcessInfo.processInfo.arguments.contains("-demo")

    private static let names = [
        "Paper Lanterns", "Northbound", "Slow Tide", "Glass Garden", "Second Winter",
        "A Rather Long Album Title That Does Not Fit", "Ember", "Quiet Machines",
    ]

    private static let overview = """
        A made-up album by a made-up band, recorded in a place that does not exist. It needs a text that is long \
        enough to be cut off after two lines on every iPhone, and this is that text.

        It also has a second paragraph, which shows only once the whole text is open.
        """

    private func id(_ name: String) -> ItemID {
        ItemID(serverID: "demo", itemID: name)
    }

    private var allAlbums: [Album] {
        Self.names.map {
            Album(
                id: id($0), title: $0, artist: "The Examples", artistID: id("artist"), year: 2026,
                genres: ["Indie", "Folk"], overview: Self.overview, isFavorite: false
            )
        }
    }

    private var allTracks: [Track] {
        Self.names.enumerated().map { index, name in
            Track(
                id: id("track \(name)"), title: "Song \(index + 1)", artist: "The Examples", albumID: id(name),
                duration: .seconds(200 + index), isFavorite: true, playCount: 10 - index
            )
        }
    }

    /// Two discs, so the screenshots show how they are separated.
    private var albumTracks: [Track] {
        (0..<10).map { index in
            Track(
                id: id("album track \(index)"), title: "Song \(index + 1)",
                artist: index == 3 ? "The Examples, A Guest" : "The Examples",
                discNumber: index / 5 + 1, trackNumber: index % 5 + 1, duration: .seconds(187 + index * 13),
                isFavorite: index == 1, playCount: 0, isLossless: true
            )
        }
    }

    func musicLibraries() async throws -> [MusicLibrary] {
        ["Music", "Live Recordings"].map { MusicLibrary(id: id($0), name: $0) }
    }
    func showOnly(_ libraries: [ItemID]?) {}
    func recentlyPlayedTracks(limit: Int) async throws -> [Track] { allTracks }
    func mostPlayedTracks(limit: Int) async throws -> [Track] { allTracks.reversed() }
    func recentlyAddedAlbums(limit: Int) async throws -> [Album] { allAlbums.reversed() }
    func albums(_ ids: [ItemID]) async throws -> [Album] {
        ids.compactMap { id in allAlbums.first { $0.id == id } }
    }
    func items(_ ids: [ItemID]) async throws -> [SearchItem] {
        let all = try await allAlbums.map(SearchItem.album) + (allTracks + albumTracks).map(SearchItem.track)
            + playlists(offset: 0, limit: 10).items.map(SearchItem.playlist)
        return all.filter { ids.contains($0.id) }
    }
    func artists(offset: Int, limit: Int) async throws -> Page<Artist> {
        Page(items: [Artist(id: id("artist"), name: "The Examples")], nextOffset: nil)
    }
    func albums(sortedBy order: AlbumOrder, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: order == .title ? allAlbums.sorted { $0.title < $1.title } : allAlbums, nextOffset: nil)
    }
    func tracks(sortedBy order: SongOrder, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: order == .recentlyAdded ? allTracks.reversed() : allTracks, nextOffset: nil)
    }
    func artists(matching text: String, offset: Int, limit: Int) async throws -> Page<Artist> {
        let all = try await artists(offset: 0, limit: limit).items
        return Page(items: all.filter { $0.name.localizedCaseInsensitiveContains(text) }, nextOffset: nil)
    }
    func albums(matching text: String, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: allAlbums.filter { $0.title.localizedCaseInsensitiveContains(text) }, nextOffset: nil)
    }
    func tracks(matching text: String, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: allTracks.filter { $0.title.localizedCaseInsensitiveContains(text) }, nextOffset: nil)
    }
    func randomTracks(limit: Int) async throws -> [Track] { allTracks.shuffled() }
    func tracks(inAlbums ids: [ItemID]) async throws -> [Track] { albumTracks }
    func albums(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: allAlbums, nextOffset: nil)
    }
    func artist(_ id: ItemID) async throws -> Artist {
        Artist(id: id, name: id.itemID == "artist" ? "The Examples" : id.itemID, overview: Self.overview)
    }
    func tracks(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: allTracks, nextOffset: nil)
    }
    func similarArtists(to id: ItemID, limit: Int) async throws -> [Artist] {
        ["The Samples", "Placeholder", "Lorem"].map { Artist(id: self.id($0), name: $0) }
    }
    func search(_ text: String, limit: Int) async throws -> SearchResults {
        SearchResults(
            artists: [], albums: allAlbums.filter { $0.title.localizedCaseInsensitiveContains(text) },
            tracks: allTracks.filter { $0.title.localizedCaseInsensitiveContains(text) }, playlists: []
        )
    }
    func otherAlbums(byArtistOf album: Album, limit: Int) async throws -> [Album] {
        allAlbums.filter { $0.id != album.id }
    }
    func createPlaylist(named name: String) async throws {}
    func options(ofPlaylist id: ItemID) async throws -> PlaylistOptions? {
        id.isFavorites ? nil : PlaylistOptions(isPublic: false, canChangeArtwork: true)
    }
    func updatePlaylist(_ id: ItemID, name: String, isPublic: Bool) async throws {}
    func setArtwork(_ jpeg: Data, ofPlaylist id: ItemID) async throws {}
    func playlists(sortedBy order: PlaylistOrder, offset: Int, limit: Int) async throws -> Page<Playlist> {
        Page(items: [
            .favorites(serverID: "demo", trackCount: allTracks.count),
            Playlist(id: id("mix"), title: "Evening Mix", trackCount: 12),
        ], nextOffset: nil)
    }
    func genres(offset: Int, limit: Int) async throws -> Page<Genre> {
        Page(items: ["Folk", "Indie"].map { Genre(id: id($0), name: $0) }, nextOffset: nil)
    }
    func albums(inGenre id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: allAlbums, nextOffset: nil)
    }
    func tracks(inAlbum id: ItemID) async throws -> [Track] { albumTracks }
    func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: id.isFavorites ? allTracks : allTracks + allTracks.prefix(4), nextOffset: nil)
    }
    func add(_ item: ItemID, toPlaylist id: ItemID) async throws {}
    func details(ofTrack id: ItemID) async throws -> TrackDetails {
        TrackDetails(
            bitrate: 320_000, hasLyrics: true, isFavorite: false,
            artist: Artist(id: self.id("artist"), name: "The Examples")
        )
    }
    func lyrics(for track: ItemID) async throws -> [LyricLine] {
        // Two singers, with a voice in the background now and then.
        (0..<30).map { index in
            // A silence after the fourth line.
            let start = Double(index * 5 + (index < 4 ? 0 : 10))
            let words = ["Line ", "\(index + 1) ", "of ", "a ", "made-", "up ", "song"].enumerated().map {
                LyricWord(text: $1, start: start + Double($0) * 0.5, end: start + Double($0 + 1) * 0.5)
            }
            return LyricLine(
                text: words.map(\.text).joined(), start: start, end: start + 4.5, words: words,
                background: index % 3 == 2 ? [LyricWord(text: "made up", start: start + 3.5, end: start + 4.5)] : [],
                singer: index / 2 % 2 == 0 ? "a" : "b", isTrailing: index / 2 % 2 == 1
            )
        }
    }
    func setFavorite(_ isFavorite: Bool, for id: ItemID) async throws {}
    func artworkURL(for artwork: Artwork, pixels: Int) -> URL { URL(filePath: "/") }

    func similarTracks(to track: ItemID, limit: Int) async throws -> [Track] { allTracks }

    func report(_ report: PlaybackReport) async throws {}

    func downloadRequest(for track: ItemID, quality: StreamingQuality) -> URLRequest {
        URLRequest(url: streamURL(for: track, quality: quality))
    }

    /// Five minutes of silence.
    func streamURL(for track: ItemID, quality: StreamingQuality) -> URL {
        let url = URL.temporaryDirectory.appending(path: "silence.wav")
        guard !FileManager.default.fileExists(atPath: url.path) else { return url }
        let sampleRate: UInt32 = 8_000
        let byteCount = sampleRate * 2 * 300
        var file = Data()
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
        }
        file.append(contentsOf: "RIFF".utf8)
        append(36 + byteCount)
        file.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16)) // size of the format block
        append(UInt16(1)) // PCM
        append(UInt16(1)) // channels
        append(sampleRate)
        append(sampleRate * 2) // bytes per second
        append(UInt16(2)) // bytes per sample
        append(UInt16(16)) // bits per sample
        file.append(contentsOf: "data".utf8)
        append(byteCount)
        file.append(Data(count: Int(byteCount)))
        try? file.write(to: url)
        return url
    }
}

/// Every file is there after a moment.
final class DemoDownloader: FileDownloader {
    private var handler: ((DownloadEvent, String) -> Void)?

    func listen(in folder: String, handler: ((DownloadEvent, String) -> Void)?) { self.handler = handler }
    func running(in folder: String) async -> Set<String> { [] }
    func cancel(_ ids: Set<String>, in folder: String) {}

    func start(_ request: URLRequest, id: String, in folder: String) {
        guard let source = request.url else { return }
        let name = "\(id).wav"
        let file = URL.temporaryDirectory.appending(path: "\(folder)/Downloads/\(name)")
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            try? FileManager.default.linkItem(at: source, to: file)
            handler?(.finished(file: name), id)
        }
    }
}
#endif
