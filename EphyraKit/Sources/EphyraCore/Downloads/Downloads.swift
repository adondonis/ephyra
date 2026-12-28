import Foundation
import Observation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An album, playlist or song that someone chose to keep on the device.
public struct DownloadedItem: Codable, Identifiable, Sendable {
    public internal(set) var item: SearchItem
    /// The IDs of its songs, in order. Nil until the server has listed them.
    var tracks: [String]?

    public var id: ItemID { item.id }
}

public enum DownloadState: Equatable, Sendable {
    case none
    /// From 0 to 1.
    case loading(Double)
    case done
    case failed
}

/// Audio on the device.
public struct LocalAudio: Equatable, Sendable {
    public let url: URL
    /// In bits per second.
    public let bitrate: Int?
}

/// The music that an account keeps on the device.
///
/// Audio files are named after their song, and whether a song is there goes by its file. So nothing is lost if files
/// arrive while the app is not running.
@MainActor @Observable
public final class Downloads {
    /// Newest first.
    public private(set) var items: [DownloadedItem] = []
    /// The last problem of everything that failed, by the ID of the song or of an item whose songs could not be listed.
    private var failures: [String: any Error] = [:]
    /// By the ID of the song, as everything below.
    private var songs: [String: Song] = [:]
    private var files: [String: File] = [:]
    private var progress: [String: Double] = [:]
    /// What the downloader is working on.
    @ObservationIgnored private var requested: Set<String> = []

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var listing: [ItemID: Task<Void, Never>] = [:]
    @ObservationIgnored private var updating: Task<Void, Never>?
    @ObservationIgnored private var lastUpdate: Date?
    @ObservationIgnored private var loadingExtras: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?

    private let source: any MusicRepository & PlaybackSource
    private let downloader: any FileDownloader
    private let settings: AppSettings
    private let fetchImage: @Sendable (URL) async throws -> Data
    /// Of the account. The downloader knows it by its name.
    private let folder: URL
    private var directory: URL { folder.appending(path: "Downloads") }
    private var artworkDirectory: URL { directory.appending(path: "Artwork") }
    private var index: URL { directory.appending(path: "index.json") }

    private struct Song: Codable {
        var track: Track
        /// What it was asked for in.
        var quality: Int?
        /// Loaded after the audio, together with `lyrics`.
        var details: TrackDetails?
        var lyrics: [LyricLine]?
    }

    private struct File {
        let name: String
        let bytes: Int
    }

    private struct Saved: Codable {
        var items: [DownloadedItem]
        var songs: [String: Song]
    }

    private static let artworkPixels = 1000
    private static let updateInterval: TimeInterval = 600

    /// Does nothing before `start`.
    /// - Parameter source: The server itself, not one that falls back to these downloads.
    public init(
        source: any MusicRepository & PlaybackSource, folder: URL, downloader: any FileDownloader,
        settings: AppSettings, fetchImage: @escaping @Sendable (URL) async throws -> Data = Downloads.image
    ) {
        self.source = source
        self.folder = folder
        self.downloader = downloader
        self.settings = settings
        self.fetchImage = fetchImage
    }

    public nonisolated static func image(at url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw JellyfinError.unexpectedResponse }
        return data
    }

    // MARK: Lifetime

    /// Reads what is there, and goes on with what is missing. For whenever the app comes to the front.
    public func start() async {
        guard !hasStarted else { return await resume() }
        hasStarted = true
        let saved = (try? Data(contentsOf: index)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        items = saved?.items ?? []
        songs = saved?.songs ?? [:]
        downloader.listen(in: folder.lastPathComponent) { [weak self] in self?.handle($0, for: $1) }
        // By name, because the system can give the same place another path, such as /private/var for /var.
        let own = [index.lastPathComponent, artworkDirectory.lastPathComponent]
        for url in contents(of: directory) where !own.contains(url.lastPathComponent) {
            let id = url.deletingPathExtension().lastPathComponent
            if songs[id] != nil {
                add(url.lastPathComponent, for: id)
            } else if saved != nil {
                // Its song was removed while the file was on its way.
                try? FileManager.default.removeItem(at: url)
            }
        }
        requested.formUnion(await downloader.running(in: folder.lastPathComponent))
        guard hasStarted else { return }
        await resume()
    }

    /// Downloads go on without the app. Their files are found by the next `start`.
    public func stop() {
        hasStarted = false
        downloader.listen(in: folder.lastPathComponent, handler: nil)
        for task in listing.values { task.cancel() }
        listing = [:]
        updating?.cancel()
        updating = nil
        loadingExtras?.cancel()
        loadingExtras = nil
        if saving != nil {
            saving?.cancel()
            write()
        }
    }

    /// Tries again whatever failed or is missing, and looks for changes of playlists.
    private func resume() async {
        guard hasStarted else { return }
        for item in items where item.tracks == nil { list(item.item) }
        requestMissing()
        loadExtras()
        await updatePlaylists()
    }

    /// For changes of the settings that also matter to downloads that have not finished.
    public func applySettings() {
        guard hasStarted else { return }
        let waiting = requested
        downloader.cancel(waiting, in: folder.lastPathComponent)
        requested = []
        progress = [:]
        requestMissing()
    }

    // MARK: Choosing what to keep

    public func download(_ item: SearchItem) {
        if items.contains(where: { $0.id == item.id }) { return retry(item.id) }
        if case .artist = item { return }
        prepareDirectory()
        items.insert(DownloadedItem(item: item), at: 0)
        if case .track(let track) = item {
            set([track], for: item.id)
        } else {
            list(item)
        }
        save()
    }

    /// Deletes the files too, unless another album or playlist needs them.
    public func remove(_ id: ItemID) {
        listing.removeValue(forKey: id)?.cancel()
        failures[id.itemID] = nil
        items.removeAll { $0.id == id }
        prune()
        save()
    }

    public func removeAll() {
        for item in items { listing.removeValue(forKey: item.id)?.cancel() }
        items = []
        prune()
        failures = [:]
        save()
    }

    /// Takes over the name and artwork of a playlist that was edited, if it is here.
    public func update(_ playlist: Playlist) {
        guard let index = items.firstIndex(where: { $0.id == playlist.id }) else { return }
        var playlist = playlist
        playlist.trackCount = items[index].tracks?.count ?? playlist.trackCount
        items[index].item = .playlist(playlist)
        loadExtras()
        save()
    }

    public func retry(_ id: ItemID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        guard let tracks = item.tracks else { return list(item.item) }
        for track in tracks { failures[track] = nil }
        requestMissing()
    }

    // MARK: What is there

    public func state(of id: ItemID) -> DownloadState {
        guard let item = items.first(where: { $0.id == id }) else {
            return songs[id.itemID] == nil ? .none : state(ofSongs: [id.itemID])
        }
        guard let tracks = item.tracks else { return failures[id.itemID] == nil ? .loading(0) : .failed }
        return state(ofSongs: tracks)
    }

    private func state(ofSongs ids: [String]) -> DownloadState {
        let missing = ids.filter { files[$0] == nil }
        if missing.isEmpty { return .done }
        if missing.allSatisfy({ failures[$0] != nil }) { return .failed }
        let loaded = missing.reduce(Double(ids.count - missing.count)) { $0 + (progress[$1] ?? 0) }
        return .loading(loaded / Double(ids.count))
    }

    /// Whether someone chose this itself. Otherwise, a song can still be there as part of an album or playlist.
    public func isChosen(_ id: ItemID) -> Bool { items.contains { $0.id == id } }

    public func isDownloaded(_ track: ItemID) -> Bool { files[track.itemID] != nil }

    /// How many of an item's songs are there. Nil until the server has listed them.
    public func songCount(of id: ItemID) -> (downloaded: Int, all: Int)? {
        items.first { $0.id == id }?.tracks.map { tracks in (tracks.count { files[$0] != nil }, tracks.count) }
    }

    public func failure(of id: ItemID) -> (any Error)? {
        guard let item = items.first(where: { $0.id == id }) else { return failures[id.itemID] }
        return failures[id.itemID] ?? item.tracks?.lazy.compactMap { self.failures[$0] }.first
    }

    /// Every song with a file, by title.
    public var allTracks: [Track] {
        songs.filter { files[$0.key] != nil }.map(\.value.track)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public var audioBytes: Int { files.values.reduce(0) { $0 + $1.bytes } }

    public func audio(for id: ItemID) -> LocalAudio? {
        guard let file = files[id.itemID] else { return nil }
        return LocalAudio(url: directory.appending(path: file.name), bitrate: bitrate(of: id.itemID, file))
    }

    private func bitrate(of id: String, _ file: File) -> Int? {
        guard let song = songs[id] else { return nil }
        if let details = song.details, let bitrate = details.bitrate,
           let quality = song.quality.flatMap(StreamingQuality.init), !quality.converts(details) { return bitrate }
        // The server does not say what it converted to.
        guard let duration = song.track.duration.map({ $0 / .seconds(1) }), duration > 0 else { return nil }
        return Int(Double(file.bytes) * 8 / duration)
    }

    /// The songs of an album or playlist, for when the server cannot be asked. Nil if none of them are here.
    public func tracks(of id: ItemID) -> [Track]? {
        if let tracks = items.first(where: { $0.id == id })?.tracks { return tracks.compactMap { songs[$0]?.track } }
        // Single songs of an album.
        let tracks = songs.values.map(\.track).filter { $0.albumID == id && isDownloaded($0.id) }
            .sorted { ($0.discNumber ?? 1, $0.trackNumber ?? 0) < ($1.discNumber ?? 1, $1.trackNumber ?? 0) }
        return tracks.isEmpty ? nil : tracks
    }

    public func details(of id: ItemID) -> TrackDetails? { songs[id.itemID]?.details }
    public func lyrics(of id: ItemID) -> [LyricLine]? { songs[id.itemID]?.lyrics }

    /// Nil if it is not on the device.
    public func artworkFile(for artwork: Artwork) -> URL? {
        guard !songs.isEmpty, let file = artworkURL(for: artwork) else { return nil }
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    // MARK: Listing songs

    private func list(_ item: SearchItem) {
        guard listing[item.id] == nil else { return }
        failures[item.id.itemID] = nil
        listing[item.id] = Task {
            do {
                let tracks = try await allTracks(of: item)
                guard !Task.isCancelled else { return }
                set(tracks, for: item.id)
                save()
            } catch {
                guard !Task.isCancelled else { return }
                failures[item.id.itemID] = error
            }
            listing[item.id] = nil
        }
    }

    private func allTracks(of item: SearchItem) async throws -> [Track] {
        if case .playlist = item { return try await source.allTracks(inPlaylist: item.id) }
        return try await source.tracks(inAlbum: item.id)
    }

    private func set(_ tracks: [Track], for id: ItemID) {
        // The IDs become file names, and they come from a server.
        let tracks = tracks.filter { Self.isSafe($0.id.itemID) }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].tracks = tracks.map(\.id.itemID)
        for track in tracks {
            if songs[track.id.itemID] == nil {
                songs[track.id.itemID] = Song(track: track)
            } else {
                songs[track.id.itemID]?.track = track
            }
        }
        prune()
        requestMissing()
        loadExtras()
    }

    private func updatePlaylists() async {
        guard settings.updatesDownloadedPlaylists, updating == nil,
              lastUpdate.map({ Date.now.timeIntervalSince($0) > Self.updateInterval }) ?? true else { return }
        let task = Task {
            var isComplete = true
            for item in items {
                guard case .playlist(var playlist) = item.item, let old = item.tracks else { continue }
                guard let tracks = try? await allTracks(of: item.item) else {
                    isComplete = false
                    continue
                }
                guard !Task.isCancelled else { return }
                // Rather a server that has trouble with its files than a playlist that someone emptied.
                if tracks.isEmpty, !old.isEmpty { continue }
                playlist.trackCount = tracks.count
                if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].item = .playlist(playlist) }
                set(tracks, for: item.id)
                save()
            }
            // Without a connection, the next time counts.
            if isComplete { lastUpdate = .now }
            updating = nil
        }
        updating = task
        await task.value
    }

    /// Forgets songs that nothing needs any more, with their files.
    private func prune() {
        let needed = Set(items.flatMap { $0.tracks ?? [] })
        let unneeded = songs.keys.filter { !needed.contains($0) }
        guard !unneeded.isEmpty else { return }
        downloader.cancel(requested.intersection(unneeded), in: folder.lastPathComponent)
        for id in unneeded {
            if let file = files.removeValue(forKey: id) {
                try? FileManager.default.removeItem(at: directory.appending(path: file.name))
            }
            songs[id] = nil
            progress[id] = nil
            failures[id] = nil
            requested.remove(id)
        }
        let artwork = Set(neededArtwork.compactMap(artworkURL).map(\.lastPathComponent))
        for file in contents(of: artworkDirectory) where !artwork.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Loading files

    private func requestMissing() {
        for id in items.flatMap({ $0.tracks ?? [] }) where files[id] == nil && !requested.contains(id) {
            guard let track = songs[id]?.track else { continue }
            let quality = settings.downloadQuality
            var request = source.downloadRequest(for: track.id, quality: quality)
            request.allowsCellularAccess = settings.downloadsOverCellular
            requested.insert(id)
            failures[id] = nil
            songs[id]?.quality = quality.rawValue
            downloader.start(request, id: id, in: folder.lastPathComponent)
        }
    }

    private func handle(_ event: DownloadEvent, for id: String) {
        guard songs[id] != nil else {
            // It was removed in the meantime.
            if case .finished(let name) = event {
                try? FileManager.default.removeItem(at: directory.appending(path: name))
            }
            return
        }
        switch event {
        case .progress(let value):
            if files[id] == nil { progress[id] = value }
        case .finished(let name):
            requested.remove(id)
            progress[id] = nil
            failures[id] = nil
            add(name, for: id)
            loadExtras()
        case .failed(let error):
            requested.remove(id)
            progress[id] = nil
            failures[id] = error
        }
    }

    private func add(_ name: String, for id: String) {
        let path = directory.appending(path: name).path
        let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber
        if let size, size.intValue > 0 { files[id] = File(name: name, bytes: size.intValue) }
    }

    /// What the full player shows beyond the audio: details, lyrics from the server, and artwork.
    private func loadExtras() {
        guard loadingExtras == nil, hasStarted else { return }
        loadingExtras = Task {
            defer { loadingExtras = nil }
            var tried: Set<String> = [], triedArtwork: Set<Artwork> = []
            // Looks again every time, because more songs arrive meanwhile.
            while !Task.isCancelled {
                if let (id, song) = songs.first(where: {
                    $0.value.details == nil && files[$0.key] != nil && !tried.contains($0.key)
                }) {
                    tried.insert(id)
                    await loadDetails(of: song.track.id)
                } else if let artwork = neededArtwork.first(where: {
                    !triedArtwork.contains($0) && artworkFile(for: $0) == nil
                }) {
                    triedArtwork.insert(artwork)
                    await loadFile(for: artwork)
                } else {
                    return
                }
            }
        }
    }

    private func loadDetails(of track: ItemID) async {
        guard let details = try? await source.details(ofTrack: track),
              let lyrics = details.hasLyrics ? try? await source.lyrics(for: track) : [],
              !Task.isCancelled else { return }
        songs[track.itemID]?.lyrics = lyrics
        songs[track.itemID]?.details = details
        save()
    }

    private func loadFile(for artwork: Artwork) async {
        let url = source.artworkURL(for: artwork, pixels: Self.artworkPixels)
        guard let file = artworkURL(for: artwork), let data = try? await fetchImage(url), !Task.isCancelled,
              // It may not be needed any more.
              neededArtwork.contains(artwork) else { return }
        try? data.write(to: file, options: .atomic)
    }

    private var neededArtwork: Set<Artwork> {
        Set(songs.values.compactMap(\.track.artwork) + items.compactMap(\.item.artwork))
    }

    // MARK: Files

    private func artworkURL(for artwork: Artwork) -> URL? {
        let name = "\(artwork.itemID.itemID)-\(artwork.tag)"
        return Self.isSafe(name) ? artworkDirectory.appending(path: name) : nil
    }

    private static func isSafe(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    private func contents(of directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    }

    /// Only here, because after signing out nothing may bring the directory back.
    private func prepareDirectory() {
        try? FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        #if canImport(Darwin)
        // It can all be downloaded again, and would fill up a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var directory = directory
        try? directory.setResourceValues(values)
        #endif
    }

    /// Waits a moment, because a lot can change at once.
    private func save() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            write()
        }
    }

    private func write() {
        saving = nil
        try? JSONEncoder().encode(Saved(items: items, songs: songs)).write(to: index, options: .atomic)
    }

    /// Lets tests wait for the server's answers.
    func finishLoading() async {
        for task in listing.values { await task.value }
        await updating?.value
        await loadingExtras?.value
    }
}
