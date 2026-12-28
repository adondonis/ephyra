public enum RepeatMode: CaseIterable, Sendable {
    case off, all, one
}

/// The tracks to play and the one being played. Never empty.
public struct PlayQueue: Sendable {
    /// Why a track is in the queue.
    public enum Origin: Hashable, Sendable {
        /// Part of the album, playlist or list that the user started.
        case source
        /// Added by the user, to come before the rest of the source.
        case next
        /// Added because it is similar, not chosen by the user. These always come last.
        case similar
    }

    /// Entries that follow each other and have the same origin.
    public struct Run: Sendable {
        public let origin: Origin
        public fileprivate(set) var entries: [Entry]
    }

    public struct Entry: Identifiable, Hashable, Sendable {
        /// Tells apart two entries for the same track.
        public let id: Int
        public let origin: Origin
        /// Position in the unshuffled list.
        fileprivate var order: Int
        public fileprivate(set) var track: Track

        public var isAutoplay: Bool { origin == .similar }
    }

    public private(set) var entries: [Entry]
    public private(set) var index: Int
    /// The name of the album, playlist or list that the tracks were chosen from.
    public let source: String?
    /// The playlist that the tracks were chosen from, if it was one.
    private let playlist: Playlist?
    public private(set) var isShuffled = false
    public var repeatMode = RepeatMode.off

    /// Nil if there are no tracks.
    public init?(_ tracks: [Track], startingAt index: Int = 0, from source: String? = nil, playlist: Playlist? = nil) {
        guard tracks.indices.contains(index) else { return nil }
        entries = tracks.enumerated().map { 
            Entry(id: $0.offset, origin: .source, order: $0.offset, track: $0.element)
        }
        self.index = index
        self.source = source
        self.playlist = playlist
    }

    public var current: Entry { entries[index] }
    /// Nil for a track that was added to the queue later, which is not in the playlist itself.
    public var currentPlaylist: Playlist? { current.origin == .source ? playlist : nil }
    public var upNext: ArraySlice<Entry> { entries[(index + 1)...] }
    /// `upNext`, divided by where the tracks are from.
    public var upNextRuns: [Run] {
        upNext.reduce(into: []) { runs, entry in
            if runs.last?.origin == entry.origin {
                runs[runs.count - 1].entries.append(entry)
            } else {
                runs.append(Run(origin: entry.origin, entries: [entry]))
            }
        }
    }
    public var hasNext: Bool { index + 1 < entries.count || repeatMode == .all }
    public var hasPrevious: Bool { index > 0 || repeatMode == .all }

    /// False at the end of the queue.
    public mutating func moveToNext() -> Bool {
        guard hasNext else { return false }
        if index + 1 < entries.count {
            index += 1
        } else {
            // Only what the user started repeats, not what they added to hear once.
            entries.removeAll { $0.origin == .next }
            index = 0
        }
        return true
    }

    /// False at the start of the queue.
    public mutating func moveToPrevious() -> Bool {
        guard hasPrevious else { return false }
        index = (index + entries.count - 1) % entries.count
        return true
    }

    public mutating func move(to id: Entry.ID) {
        index = entries.firstIndex { $0.id == id } ?? index
    }

    /// Like `move(to:)`, but tracks that the user added still come next if this passes over them to one that the user
    /// did not add.
    public mutating func skip(to id: Entry.ID) {
        let passed = upNext.prefix { $0.id != id }.filter { $0.origin == .next }
        move(to: id)
        guard current.id == id, current.origin != .next, !passed.isEmpty else { return }
        entries.removeAll(where: passed.contains)
        move(to: id)
        insert(passed, at: index + 1)
    }

    /// Both positions count within `upNext`. As in a list, the destination is where the entry goes before it is
    /// taken out of its old place.
    public mutating func moveUpNext(from source: Int, to destination: Int) {
        guard upNext.indices.contains(index + 1 + source), (0...upNext.count).contains(destination) else { return }
        let entry = entries.remove(at: index + 1 + source)
        entries.insert(entry, at: index + 1 + (destination > source ? destination - 1 : destination))
        if !isShuffled {
            for index in entries.indices { entries[index].order = index }
        }
    }

    /// Puts tracks right after the current one, also once shuffling is undone.
    mutating func addNext(_ tracks: [Track]) {
        insert(added(tracks), at: index + 1)
    }

    /// Puts tracks after those that the user added before, but ahead of the rest of the source.
    mutating func addToQueue(_ tracks: [Track]) {
        insert(added(tracks), at: endOfAdded)
    }

    /// Removes the tracks to come that the user added.
    mutating func removeAdded() {
        entries = entries[...index] + upNext.filter { $0.origin != .next }
    }

    /// The tracks to come that the user added.
    var added: [Track] { upNext.filter { $0.origin == .next }.map(\.track) }

    /// Where the tracks end that the user added to come next.
    private var endOfAdded: Int { index + 1 + upNext.prefix { $0.origin == .next }.count }

    private func added(_ tracks: [Track]) -> [Entry] {
        let id = (entries.map(\.id).max() ?? -1) + 1
        return tracks.enumerated().map { Entry(id: id + $0.offset, origin: .next, order: 0, track: $0.element) }
    }

    /// The entries stay behind the one before them once shuffling is undone.
    private mutating func insert(_ new: [Entry], at position: Int) {
        let order = entries[position - 1].order + 1
        for index in entries.indices where entries[index].order >= order { entries[index].order += new.count }
        var new = new
        for index in new.indices { new[index].order = order + index }
        entries.insert(contentsOf: new, at: position)
    }

    /// Adds the next part of the list that the tracks were chosen from. While shuffled, its tracks are mixed in among
    /// those to come. Only before any similar tracks are added, because those come last.
    mutating func addChosen(_ tracks: [Track]) {
        var id = (entries.map(\.id).max() ?? -1) + 1
        var order = (entries.map(\.order).max() ?? -1) + 1
        // Not between tracks that the user wants to hear next.
        let start = endOfAdded
        for track in tracks {
            let entry = Entry(id: id, origin: .source, order: order, track: track)
            entries.insert(entry, at: isShuffled ? .random(in: start...entries.count) : entries.count)
            id += 1
            order += 1
        }
    }

    /// Leaves out tracks that are in the queue already.
    mutating func addSimilar(_ tracks: [Track]) {
        var known = Set(entries.map(\.track.id))
        var id = (entries.map(\.id).max() ?? -1) + 1
        var order = (entries.map(\.order).max() ?? -1) + 1
        for track in tracks where known.insert(track.id).inserted {
            entries.append(Entry(id: id, origin: .similar, order: order, track: track))
            id += 1
            order += 1
        }
    }

    mutating func removeSimilar() {
        entries = entries[...index] + upNext.filter { !$0.isAutoplay }
    }

    mutating func setFavorite(_ isFavorite: Bool, for id: ItemID) {
        for index in entries.indices where entries[index].track.id == id {
            entries[index].track.isFavorite = isFavorite
        }
    }

    /// Shuffling puts every other track of the source after the current one, and after those that the user added to
    /// come next. Undoing it restores the original order.
    public mutating func setShuffled(_ shuffled: Bool) {
        guard shuffled != isShuffled else { return }
        let current = current
        if shuffled {
            let similar = upNext.filter(\.isAutoplay)
            let added = entries.filter { $0.origin == .next && $0.id != current.id }
            let next = upNext.filter { $0.origin == .next }
            let heard = added.filter { !next.contains($0) }
            let others = entries.filter { $0.id != current.id && !similar.contains($0) && !added.contains($0) }
            entries = heard + [current] + next + others.shuffled() + similar
        } else {
            entries.sort { $0.order < $1.order }
        }
        isShuffled = shuffled
        move(to: current.id)
    }
}
