import EphyraCore
import SwiftUI

/// How much room the tab bar takes. While something plays, the system minimizes it on the way down, which makes
/// place for the mini player. Otherwise it stays whole and only gets a little smaller.
@MainActor @Observable
final class TabBarState {
    /// Turns minimizing off for a moment, which also expands the bar, but without an animation.
    private var isExpanding = false
    @ObservationIgnored private var isScrolledDown = false
    @ObservationIgnored private var expansion: Task<Void, Never>?

    var hasPlayer = false {
        didSet { updateSize() }
    }
    var reduceMotion = false {
        didSet { updateSize() }
    }
    @ObservationIgnored weak var controller: UITabBarController?
    @ObservationIgnored private var scale: CGFloat = 1

    var minimizeBehavior: TabBarMinimizeBehavior {
        hasPlayer && !isExpanding ? .onScrollDown : .never
    }

    func scrolled(down: Bool) {
        guard down != isScrolledDown else { return }
        isScrolledDown = down
        updateSize()
        expansion?.cancel()
        isExpanding = false
        guard !down, hasPlayer else { return }
        // Not in the middle of the layout that reported the scrolling.
        expansion = Task {
            guard !Task.isCancelled, let controller, !TabBarExpansion.expand(controller) else { return }
            isExpanding = true
            // Until the bar has expanded. Then it can minimize again.
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { isExpanding = false }
        }
    }

    private func updateSize() {
        // An iPad has the tabs at the top, where they are not in the way.
        guard let tabBar = controller?.tabBar, tabBar.traitCollection.userInterfaceIdiom == .phone else { return }
        let target: CGFloat = isScrolledDown && !hasPlayer && !reduceMotion ? 0.88 : 1
        guard target != scale else { return }
        scale = target
        let layer = tabBar.layer
        // Only what is inside, because the system lays out the bar itself.
        let animation = CASpringAnimation(perceptualDuration: 0.35, bounce: 0)
        animation.keyPath = "sublayerTransform"
        animation.fromValue = (layer.presentation() ?? layer).sublayerTransform
        animation.toValue = CATransform3DMakeScale(target, target, 1)
        animation.duration = animation.settlingDuration
        layer.sublayerTransform = CATransform3DMakeScale(target, target, 1)
        layer.add(animation, forKey: "size")
    }
}

/// Finds the tab bar controller that it is shown in. Invisible.
struct TabBarFinder: UIViewRepresentable {
    let state: TabBarState

    func makeUIView(context: Context) -> FinderView { FinderView(state: state) }
    func updateUIView(_ view: FinderView, context: Context) {}

    final class FinderView: UIView {
        private let state: TabBarState

        init(state: TabBarState) {
            self.state = state
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            let controllers = sequence(first: self as UIResponder, next: \.next)
            if let found = controllers.lazy.compactMap({ $0 as? UITabBarController }).first {
                state.controller = found
            }
        }
    }
}

private struct ScrollingMovesTabBar: ViewModifier {
    private struct Position: Equatable {
        let offset: Double
        let end: Double
    }

    /// Not observed, or every step would update the page.
    private final class Storage {
        var tracker = ScrollTracker()
    }

    @Environment(TabBarState.self) private var tabBar
    @State private var storage = Storage()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Position.self) { geometry in
                let insets = geometry.contentInsets
                return Position(
                    offset: geometry.contentOffset.y + insets.top,
                    end: geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height
                )
            } action: { _, position in
                storage.tracker.scroll(to: position.offset, end: position.end)
                tabBar.scrolled(down: storage.tracker.isDown)
            }
            // The bar is whole on every new page.
            .onAppear {
                storage.tracker = ScrollTracker()
                tabBar.scrolled(down: false)
            }
    }
}

extension View {
    /// For every page that scrolls: makes the tab bar smaller on the way down, and larger again on the way up.
    func scrollingMovesTabBar() -> some View { modifier(ScrollingMovesTabBar()) }
}
