/// Tells whether someone is scrolling down into a page, or has started back up.
public struct ScrollTracker: Sendable {
    public private(set) var isDown = false

    /// The furthest point in the current direction.
    private var turningPoint: Double?

    /// Small enough to react at once, large enough to ignore a resting finger.
    static let downDistance = 10.0
    static let upDistance = 40.0

    public init() {}

    /// - Parameters:
    ///   - offset: Points from the top.
    ///   - end: The largest offset without bouncing.
    public mutating func scroll(to offset: Double, end: Double) {
        // Bouncing back from either end is not a change of direction.
        let offset = min(max(offset, 0), max(end, 0))
        let last = turningPoint ?? offset
        turningPoint = isDown ? max(last, offset) : min(last, offset)
        let distance = offset - (turningPoint ?? offset)
        if isDown ? distance <= -Self.upDistance || offset == 0 : distance >= Self.downDistance {
            isDown.toggle()
            turningPoint = offset
        }
    }
}
