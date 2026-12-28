import Foundation
import Observation

/// The albums, playlists and songs at the top of the library, in the order they were pinned.
@MainActor @Observable
public final class Pins {
    public private(set) var items: [SearchItem]

    private let file: URL
    public static let limit = 6

    public var isFull: Bool { items.count >= Self.limit }

    /// Starts with what `file` holds from last time.
    public init(file: URL) {
        self.file = file
        items = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([SearchItem].self, from: $0) } ?? []
    }

    public func contains(_ id: ItemID) -> Bool { items.contains { $0.id == id } }

    /// Does nothing if there is no room.
    public func add(_ item: SearchItem) {
        guard !isFull, !contains(item.id) else { return }
        items.append(item)
        save()
    }

    public func remove(_ id: ItemID) {
        items.removeAll { $0.id == id }
        save()
    }

    /// Replaces what was pinned with a newer version of it.
    public func update(_ item: SearchItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
        save()
    }

    /// Picks up new titles and artwork, and drops what the server no longer has.
    public func refresh(from repository: any MusicRepository) async {
        let asked = Set(items.map(\.id))
        // Without an answer, for example while offline, everything stays.
        guard !asked.isEmpty, let found = try? await repository.items(Array(asked)) else { return }
        let latest = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The pins may have changed in the meantime.
        let updated = items.compactMap { latest[$0.id] ?? (asked.contains($0.id) ? nil : $0) }
        guard updated != items else { return }
        items = updated
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}
