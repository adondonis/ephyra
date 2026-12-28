/// The tracks on one disc of an album.
public struct Disc: Identifiable, Sendable {
    public let number: Int
    public internal(set) var tracks: [Track]

    public var id: Int { number }

    /// Keeps the order of `tracks`. A track without a disc number counts as disc 1.
    public static func grouping(_ tracks: [Track]) -> [Disc] {
        var discs: [Disc] = []
        for track in tracks {
            let number = track.discNumber ?? 1
            if let index = discs.firstIndex(where: { $0.number == number }) {
                discs[index].tracks.append(track)
            } else {
                discs.append(Disc(number: number, tracks: [track]))
            }
        }
        return discs
    }
}
