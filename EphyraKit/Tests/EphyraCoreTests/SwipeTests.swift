import EphyraCore
import Testing

struct SwipeTests {
    @Test func projectsLikeAScrollView() {
        #expect(abs(Swipe.projection(velocity: 1000) - 499) < 0.001)
        #expect(abs(Swipe.projection(velocity: -1000) + 499) < 0.001)
    }

    @Test func edgesGiveWayLessAndLess() {
        #expect(Swipe.rubberBand(-5, limit: 100) == 0)
        let steps = [10.0, 100, 1000, 100_000].map { Swipe.rubberBand($0, limit: 100) }
        #expect(steps == steps.sorted())
        #expect(steps[0] < 10)
        #expect(steps[3] < 100)
    }

    @Test func opensAfterAThirdAndClosesAfterHalf() {
        #expect(Swipe.endsOpen(wasOpen: false, projected: 0.4))
        #expect(!Swipe.endsOpen(wasOpen: false, projected: 0.3))
        #expect(!Swipe.endsOpen(wasOpen: true, projected: 0.45))
        #expect(Swipe.endsOpen(wasOpen: true, projected: 0.55))
    }
}
