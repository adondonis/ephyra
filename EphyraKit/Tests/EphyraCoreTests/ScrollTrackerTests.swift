@testable import EphyraCore
import Testing

struct ScrollTrackerTests {
    /// Whether the page counts as scrolled down after each step.
    private func directions(_ offsets: [Double], end: Double = 1000) -> [Bool] {
        var tracker = ScrollTracker()
        return offsets.map {
            tracker.scroll(to: $0, end: end)
            return tracker.isDown
        }
    }

    @Test func aShortWayUpIsEnough() {
        #expect(directions([0, 5, 20, 500, 470, 460, 455]) == [false, false, true, true, true, false, false])
    }

    @Test func distanceCountsFromTheTurningPoint() {
        #expect(directions([0, 300, 280, 320, 285, 280]) == [false, true, true, true, true, false])
        #expect(directions([500, 400, 405, 410]) == [false, false, false, true])
    }

    @Test func bouncingIsNotScrolling() {
        #expect(directions([0, 990, 1080, 1000]) == [false, true, true, true])
        #expect(directions([0, -90, 0]) == [false, false, false])
    }

    @Test func theTopAlwaysCountsAsUp() {
        #expect(directions([0, 15, 0]) == [false, true, false])
        #expect(directions([0, 50], end: -20) == [false, false])
    }
}
