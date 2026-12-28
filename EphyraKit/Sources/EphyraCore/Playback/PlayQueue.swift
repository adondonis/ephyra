public enum RepeatMode: CaseIterable, Sendable {
    case off, all, one
}

/// The tracks to play and the one being played. Never empty.
public struct PlayQueue: Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        /// Tells apart two entries for the same track.
        public let id: Int
        /// Added because it is similar, not chosen by the user. These always come last.
        public let isAutoplay: Bool
        /// Position in the unshuffled list.
        fileprivate var order: Int
        public fileprivate(set) var track: Track
    }

    public private(set) var entries: [Entry]
    public private(set) var index: Int
    /// The name of the album, playlist or list that the tracks were chosen from.
    public let source: String?
    public private(set) var isShuffled = false
    public var repeatMode = RepeatMode.off

    /// Nil if there are no tracks.
    public init?(_ tracks: [Track], startingAt index: Int = 0, from source: String? = nil) {
        guard tracks.indices.contains(index) else { return nil }
        entries = tracks.enumerated().map { Entry(id: $0.offset, isAutoplay: false, order: $0.offset, track: $0.element) }
        self.index = index
        self.source = source
    }

    public var current: Entry { entries[index] }
    public var upNext: ArraySlice<Entry> { entries[(index + 1)...] }
    public var hasNext: Bool { index + 1 < entries.count || repeatMode == .all }
    public var hasPrevious: Bool { index > 0 || repeatMode == .all }

    /// False at the end of the queue.
    public mutating func moveToNext() -> Bool {
        guard hasNext else { return false }
        index = (index + 1) % entries.count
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

    /// Adds the next part of the list that the tracks were chosen from. While shuffled, its tracks are mixed in among
    /// those to come. Only before any similar tracks are added, because those come last.
    mutating func addChosen(_ tracks: [Track]) {
        var id = (entries.map(\.id).max() ?? -1) + 1
        var order = (entries.map(\.order).max() ?? -1) + 1
        for track in tracks {
            let entry = Entry(id: id, isAutoplay: false, order: order, track: track)
            entries.insert(entry, at: isShuffled ? .random(in: (index + 1)...entries.count) : entries.count)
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
            entries.append(Entry(id: id, isAutoplay: true, order: order, track: track))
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

    /// Shuffling puts every other chosen track after the current one. Undoing it restores the original order.
    public mutating func setShuffled(_ shuffled: Bool) {
        guard shuffled != isShuffled else { return }
        let current = current
        if shuffled {
            let similar = upNext.filter(\.isAutoplay)
            let others = entries.filter { $0.id != current.id && !similar.contains($0) }
            entries = [current] + others.shuffled() + similar
        } else {
            entries.sort { $0.order < $1.order }
        }
        isShuffled = shuffled
        move(to: current.id)
    }
}
