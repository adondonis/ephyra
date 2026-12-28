import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the services need to know about a song, and whether something they found is that song.
struct Song: Sendable {
    let title: String
    let artist: String
    let album: String
    /// Seconds.
    let duration: Double?
    /// The main artist, without guests.
    let firstArtist: String

    /// Nil if there is not enough to go by.
    init?(_ track: Track) {
        guard let artist = track.artist ?? track.albumArtist, !artist.isEmpty, !track.title.isEmpty else { return nil }
        title = track.title.trimmingCharacters(in: .whitespaces)
        self.artist = artist
        album = track.albumTitle ?? ""
        duration = track.duration.map { $0 / .seconds(1) }
        // A name can contain a comma itself, which the album's artist shows.
        firstArtist = if let main = track.albumArtist, !main.isEmpty, artist.hasPrefix(main) {
            main
        } else {
            artist.components(separatedBy: ", ")[0]
        }
    }

    func matches(title: String, artists: [String], duration: Double?) -> Bool {
        if let duration, let own = self.duration, abs(duration - own) > 3 { return false }
        guard Self.key(Self.mainTitle(title)) == Self.key(Self.mainTitle(self.title)) else { return false }
        let own = Self.key(artist)
        return artists.contains {
            let other = Self.key($0)
            return !other.isEmpty && (own.contains(other) || other.contains(own))
        }
    }

    /// Without guests and "Remastered", which not everyone writes. "Live" or "Remix" is another recording.
    private static func mainTitle(_ title: String) -> String {
        title
            .replacing(/\s*[(\[](?:feat|ft|featuring|with)\b[^)\]]*[)\]]/.ignoresCase(), with: "")
            .replacing(/\s*[(\[][^)\]]*\bremaster(?:ed)?\b[^)\]]*[)\]]/.ignoresCase(), with: "")
            .replacing(/\s+-\s+[^-]*\bremaster(?:ed)?\b.*$/.ignoresCase(), with: "")
            .replacing(/\s+(?:feat|ft)\.\s.*$/.ignoresCase(), with: "")
    }

    private static func key(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let key = folded.filter { $0.isLetter || $0.isNumber }
        return key.isEmpty ? folded : key
    }
}

/// An online service that has lyrics.
struct LyricsService: Sendable {
    /// Returns nil if there is nothing at the address.
    typealias Fetch = @Sendable (URL) async throws -> Data?

    let source: LyricsSource
    /// Returns nothing if the service does not have the song.
    let lyrics: @Sendable (Song, Fetch) async throws -> [LyricLine]

    static let all = [betterLyrics, lrcRed, lrclib, netEase]

    static let betterLyrics = LyricsService(source: .betterLyrics) { song, fetch in
        struct Response: Decodable { let ttml: String }
        // It only answers for what it already knows, under the names that someone else asked with.
        for (artist, album) in [(song.artist, song.album), (song.firstArtist, "")] {
            var query = ["s": song.title, "a": artist]
            if !album.isEmpty { query["al"] = album }
            query["d"] = song.duration.map { String(Int($0.rounded())) }
            guard let data = try await fetch(url("https://api.betterlyrics.org/getLyrics", query)) else { continue }
            let text = try JSONDecoder().decode(Response.self, from: data).ttml
            if let lines = TTMLParser.lines(in: text), !lines.isEmpty { return lines }
        }
        return []
    }

    static let lrcRed = LyricsService(source: .lrcRed) { song, fetch in
        struct Response: Decodable {
            struct Hit: Decodable {
                let isrc: String
                let title: String
                let artist: String
                let album: String?
                let duration: Double?
            }
            let hits: [Hit]
        }
        let search = url("https://lrc.red/search.json", ["q": "\(song.title) \(song.firstArtist)"])
        guard let data = try await fetch(search) else { return [] }
        let hits = try JSONDecoder().decode(Response.self, from: data).hits.filter {
            song.matches(title: $0.title, artists: [$0.artist], duration: $0.duration)
                && $0.isrc.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
        // The same album is most likely the same recording.
        guard let hit = hits.first(where: { $0.album?.lowercased() == song.album.lowercased() }) ?? hits.first,
              let file = try await fetch(url("https://lrc.red/s/\(hit.isrc).ttml"))
        else { return [] }
        return TTMLParser.lines(in: String(decoding: file, as: UTF8.self)) ?? []
    }

    static let lrclib = LyricsService(source: .lrclib) { song, fetch in
        struct Response: Decodable {
            let instrumental: Bool?
            let plainLyrics: String?
            let syncedLyrics: String?
            let lyricsfile: String?
        }
        for artist in song.artist == song.firstArtist ? [song.artist] : [song.firstArtist, song.artist] {
            var query = ["track_name": song.title, "artist_name": artist]
            query["duration"] = song.duration.map { String(Int($0.rounded())) }
            guard let data = try await fetch(url("https://lrclib.net/api/get", query)) else { continue }
            let response = try JSONDecoder().decode(Response.self, from: data)
            if response.instrumental == true { return [] }
            let versions = [
                response.lyricsfile.map(LyricFormats.lyricsfile), response.syncedLyrics.map(LyricFormats.lrc),
                response.plainLyrics.map(LyricFormats.plain),
            ].compactMap(\.self).filter { !$0.isEmpty }
            // The first of the richest.
            return versions.reduce(nil) { best, lines -> [LyricLine]? in
                guard let best else { return lines }
                return LyricsRichness(best) < LyricsRichness(lines) ? lines : best
            } ?? []
        }
        return []
    }

    static let netEase = LyricsService(source: .netEase) { song, fetch in
        struct Search: Decodable {
            struct Result: Decodable { let songs: [Found]? }
            struct Found: Decodable {
                struct Name: Decodable { let name: String? }
                let id: Int
                let name: String
                let artists: [Name]
                let album: Name?
                /// Milliseconds.
                let duration: Double
            }
            let result: Result?
        }
        struct Response: Decodable {
            struct Text: Decodable { let lyric: String? }
            let lrc: Text?
            let yrc: Text?
        }
        let search = url("https://music.163.com/api/search/get", [
            "s": "\(song.title) \(song.firstArtist)", "type": "1", "limit": "10",
        ])
        guard let data = try await fetch(search) else { return [] }
        let songs = (try JSONDecoder().decode(Search.self, from: data).result?.songs ?? []).filter {
            song.matches(title: $0.name, artists: $0.artists.compactMap(\.name), duration: $0.duration / 1000)
        }
        guard let found = songs.first(where: { $0.album?.name?.lowercased() == song.album.lowercased() }) ?? songs.first,
              let file = try await fetch(url("https://music.163.com/api/song/lyric/v1", [
                  "id": String(found.id), "lv": "1", "yv": "1", "tv": "-1",
              ]))
        else { return [] }
        let response = try JSONDecoder().decode(Response.self, from: file)
        let words = withoutCredits(LyricFormats.yrc(response.yrc?.lyric ?? ""))
        return words.isEmpty ? withoutCredits(LyricFormats.lrc(response.lrc?.lyric ?? "")) : words
    }

    /// NetEase puts who made the song ("作词 : Name") and "instrumental, please enjoy" among the lines.
    private static func withoutCredits(_ lines: [LyricLine]) -> [LyricLine] {
        let sung = lines.filter {
            $0.text.prefixMatch(of: /[^:：]{0,20}\p{Han}[^:：]{0,20}[:：]/) == nil && !$0.text.contains("纯音乐，请欣赏")
        }
        return sung.contains { !$0.text.isEmpty } ? Array(sung.drop { $0.text.isEmpty }) : []
    }

    private static func url(_ address: String, _ query: [String: String] = [:]) -> URL {
        var components = URLComponents(string: address)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) }
            // A plus would otherwise be read as a space.
            components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        }
        return components.url!
    }

    struct Busy: Error {
        /// Seconds.
        let wait: Double
    }

    /// Says nothing about the user or their server.
    static let web: Fetch = { url in
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch response.statusCode {
        case 200..<300: return data
        // Better Lyrics answers 401 for songs it does not have yet.
        case 401, 404: return nil
        case 429:
            throw Busy(wait: response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60)
        default: throw URLError(.badServerResponse)
        }
    }

    /// Says which app is asking, as lrc.red wants to know.
    private static let userAgent = "Ephyra (https://github.com/adondonis/ephyra)"

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()
}
