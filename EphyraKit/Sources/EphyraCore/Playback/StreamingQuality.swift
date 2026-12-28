/// The highest bitrate to stream at, in kilobits per second. The server converts files that are above it.
public enum StreamingQuality: Int, CaseIterable, Sendable {
    case original = 0, kbps320 = 320, kbps256 = 256, kbps192 = 192, kbps128 = 128

    /// In bits per second. Nil without a limit.
    var limit: Int? { self == .original ? nil : rawValue * 1000 }

    /// Files up to this bitrate stay as they are. Slightly above the limit: a file that is at the limit already, but has
    /// some artwork inside, would only get worse from converting it.
    var highestUnconverted: Int? { limit.map { $0 * 11 / 10 } }

    func converts(_ details: TrackDetails) -> Bool {
        guard details.isPlayable else { return true }
        guard let highestUnconverted, let bitrate = details.fileBitrate ?? details.bitrate else { return false }
        return bitrate > highestUnconverted
    }
}
