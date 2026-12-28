/// The physics of letting go of something that was dragged.
public enum Swipe {
    /// How far something thrown at this speed (points per second) would travel if it slowed down like a scroll view.
    public static func projection(velocity: Double) -> Double {
        let decelerationRate = 0.998
        return velocity / 1000 * decelerationRate / (1 - decelerationRate)
    }

    /// Dragging past an edge moves less and less, and never further than `limit`.
    public static func rubberBand(_ distance: Double, limit: Double) -> Double {
        guard distance > 0 else { return 0 }
        return (1 - 1 / (distance * 0.55 / limit + 1)) * limit
    }

    /// Whether something ends up open, from 0 (closed) to 1 (open). `projected` is where its momentum would take it.
    /// About a third of the way is enough to open. Closing takes half, so that a short, slow swipe does not do it.
    public static func endsOpen(wasOpen: Bool, projected: Double) -> Bool {
        projected > (wasOpen ? 0.5 : 0.35)
    }
}
