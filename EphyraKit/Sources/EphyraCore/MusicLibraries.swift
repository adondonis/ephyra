import Foundation
import Observation

/// One of the music libraries that the server is divided into.
public struct MusicLibrary: Hashable, Codable, Identifiable, Sendable {
    public let id: ItemID
    public var name: String

    public init(id: ItemID, name: String) {
        self.id = id
        self.name = name
    }
}

/// Which of an account's music libraries the app shows.
@MainActor @Observable
public final class MusicLibraries {
    public private(set) var all: [MusicLibrary]
    /// Changes when pages have to load again.
    public private(set) var revision = 0
    public private(set) var failure: (any Error)?

    /// The hidden ones are remembered, not the shown ones, so that a new library shows up by itself.
    private var hidden: Set<ItemID>
    @ObservationIgnored private var hasChanges = false
    private let repository: any MusicRepository
    private let file: URL
    private let homeCache: URL

    private struct Saved: Codable {
        var all: [MusicLibrary]
        var hidden: Set<ItemID>
    }

    /// Starts with what `file` holds from last time.
    /// - Parameter homeCache: Holds music from the libraries shown so far, so a change deletes it.
    public init(repository: any MusicRepository, file: URL, homeCache: URL) {
        self.repository = repository
        self.file = file
        self.homeCache = homeCache
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        all = saved?.all ?? []
        hidden = saved?.hidden ?? []
        filter()
    }

    public func isShown(_ id: ItemID) -> Bool { !hidden.contains(id) }

    /// The last one stays.
    public func canHide(_ id: ItemID) -> Bool {
        all.contains { $0.id != id && isShown($0.id) }
    }

    /// New requests follow this at once. Pages that are open wait for `applyChanges`.
    public func setShown(_ isShown: Bool, for id: ItemID) {
        guard isShown != self.isShown(id), isShown || canHide(id) else { return }
        if isShown { hidden.remove(id) } else { hidden.insert(id) }
        hasChanges = true
        filter()
        save()
        try? FileManager.default.removeItem(at: homeCache)
    }

    /// Makes pages load again if anything changed. Separate, because that also closes sheets above them.
    public func applyChanges() {
        guard hasChanges else { return }
        hasChanges = false
        revision += 1
    }

    /// Asks the server which libraries there are.
    public func refresh() async {
        do {
            let latest = try await repository.musicLibraries()
            failure = nil
            guard latest != all else { return }
            all = latest
            filter()
            save()
        } catch {
            guard !Task.isCancelled else { return }
            failure = error
        }
    }

    private func filter() {
        let shown = all.map(\.id).filter(isShown)
        // Without a filter if possible, which is faster. Also if every library that was shown is gone.
        repository.showOnly(shown.isEmpty || shown.count == all.count ? nil : shown)
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(Saved(all: all, hidden: hidden)).write(to: file, options: .atomic)
    }
}
