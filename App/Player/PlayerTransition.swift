import EphyraCore
import SwiftUI

/// Moves between the mini player and the full player. The mini player grows into the full one, by a tap or along
/// with a finger, and can be turned around at any moment.
@MainActor @Observable
final class PlayerTransition {
    /// 0 is the mini player and 1 the full player.
    private(set) var progress: CGFloat = 0
    private(set) var isOpen = false
    /// From the first movement until the full player is gone again.
    private(set) var isCovering = false
    /// The full player is at rest and hides everything else.
    private(set) var isSettledOpen = false
    /// Fades instead of moving.
    var reduceMotion = false

    // Where things are on screen, without any movement.
    var miniFrame = CGRect.zero
    /// Within the mini player.
    var miniArtworkFrame = CGRect.zero
    /// Within the full player.
    var coverFrame = CGRect.zero
    var origin = CGPoint.zero

    /// Where the card is right now, also in the middle of an animation, when `progress` is already at its end.
    @ObservationIgnored fileprivate var shownProgress: CGFloat = 0
    @ObservationIgnored private var isDragging = false
    /// The current drag goes sideways, so it is not meant for the player.
    @ObservationIgnored private var isIgnoringDrag = false
    /// Changes with every drag.
    @ObservationIgnored private(set) var dragNumber = 0
    /// Where the card was when the finger caught it.
    @ObservationIgnored private var caughtProgress: CGFloat = 0
    /// How far the finger had moved by then.
    @ObservationIgnored private var caughtTranslation: CGFloat = 0
    /// Where the finger is, also when nothing follows it.
    @ObservationIgnored private var draggedProgress: CGFloat = 0
    @ObservationIgnored private var generation = 0

    /// How far the top edge travels.
    var distance: CGFloat { max(miniFrame.minY, 1) }

    func open() { settle(open: true, with: Motion.tap) }
    func close() { settle(open: false, with: Motion.tap) }

    /// - Parameter translation: Positive is down.
    func drag(by translation: CGSize) {
        guard !isIgnoringDrag else { return }
        if !isDragging {
            dragNumber += 1
            guard abs(translation.height) >= abs(translation.width) else {
                isIgnoringDrag = true
                return
            }
            isDragging = true
            isCovering = true
            isSettledOpen = false
            caughtProgress = shownProgress
            // Without the distance it takes to recognize a drag, by which the card would jump.
            caughtTranslation = min(max(translation.height, -PlayerDrag.minimumDistance), PlayerDrag.minimumDistance)
        }
        let target = caughtProgress - (translation.height - caughtTranslation) / distance
        draggedProgress = max(target, 0)
        if target > 1 {
            draggedProgress = 1 + Swipe.rubberBand((target - 1) * distance, limit: 60) / distance
        }
        guard !reduceMotion else { return }
        withAnimation(Motion.tracking) { progress = draggedProgress }
    }

    /// - Parameter velocity: Points per second. Positive is down.
    func endDrag(velocity: CGFloat) {
        isIgnoringDrag = false
        guard isDragging else { return }
        isDragging = false
        let projected = draggedProgress - Swipe.projection(velocity: velocity) / distance
        settle(open: Swipe.endsOpen(wasOpen: isOpen, projected: projected), with: Motion.release)
    }

    /// Ends a drag that the system took away, unless it has ended already.
    func cancelDrag(_ number: Int) {
        if number == dragNumber { endDrag(velocity: 0) }
    }

    private func settle(open: Bool, with animation: Animation) {
        isOpen = open
        isCovering = true
        if !open { isSettledOpen = false }
        generation += 1
        let current = generation
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            progress = open ? 1 : 0
        } completion: { [weak self] in
            // Another tap or drag may have taken over.
            guard let self, current == generation, !isDragging else { return }
            if open { isSettledOpen = true } else { isCovering = false }
        }
    }
}

/// How far `progress` is between two points, from 0 to 1.
private func ramp(_ progress: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
    min(max((progress - start) / (end - start), 0), 1)
}

private func mix(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
    start + (end - start) * progress
}

// MARK: Dragging

private struct PlayerDrag: ViewModifier {
    static let minimumDistance: CGFloat = 10

    @Environment(PlayerTransition.self) private var transition
    @GestureState private var isActive = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            // Before the buttons it is on, which still get every tap.
            .highPriorityGesture(
                // Global, because the view moves along with the finger.
                DragGesture(minimumDistance: Self.minimumDistance, coordinateSpace: .global)
                    .updating($isActive) { _, isActive, _ in isActive = true }
                    .onChanged { transition.drag(by: $0.translation) }
                    .onEnded { transition.endDrag(velocity: $0.velocity.height) }
            )
            .onChange(of: isActive) { _, isActive in
                guard !isActive else { return }
                // The system can cancel a drag without ending it. A normal end comes first, with its velocity.
                // By the time this runs, the next drag may have begun.
                let number = transition.dragNumber
                Task { transition.cancelDrag(number) }
            }
    }
}

// MARK: Moving

/// The full player as a card that grows out of the mini player.
private struct CardEffect: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    /// Where the card starts and ends, within the full player.
    let mini: CGRect
    let full: CGRect
    let distance: CGFloat
    let reduceMotion: Bool
    /// Is told about every step of an animation.
    let onStep: (CGFloat) -> Void

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let _ = onStep(progress)
        let left = mix(mini.minX, full.minX, progress)
        let right = mix(mini.maxX, full.maxX, progress)
        // The bottom edge stays below the screen's when a swipe overshoots.
        let height = mix(mini.height, full.height, progress) + max(progress - 1, 0) * distance
        // Square at the end, because not every screen has round corners.
        let radius = min(40 * ramp(1 - progress, from: 0, to: 0.08), height / 2)
        let card = CGRect(x: left, y: full.minY, width: max(right - left, 0), height: max(height, 0))
        content
            .clipShape(CardShape(card: reduceMotion ? full : card, radius: reduceMotion ? 0 : radius))
            .offset(y: reduceMotion ? 0 : (1 - progress) * distance)
            .opacity(reduceMotion ? progress : ramp(progress, from: 0, to: 0.1))
    }
}

private struct CardShape: Shape {
    let card: CGRect
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: card, cornerRadius: radius, style: .continuous)
    }
}

/// Fades between two points of the way.
private struct FadeEffect: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    let start: CGFloat
    let end: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(ramp(progress, from: start, to: end))
    }
}

private struct PlayerCard: ViewModifier {
    @Environment(PlayerTransition.self) private var transition

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let size = geometry.size
            let origin = geometry.frame(in: .global).origin
            content
                .frame(width: size.width, height: size.height)
                .modifier(CardEffect(
                    progress: transition.progress,
                    mini: transition.miniFrame.offsetBy(dx: -origin.x, dy: -origin.y),
                    full: CGRect(
                        x: -insets.leading, y: -insets.top,
                        width: size.width + insets.leading + insets.trailing,
                        height: size.height + insets.top + insets.bottom
                    ),
                    distance: transition.distance, reduceMotion: transition.reduceMotion,
                    onStep: { transition.shownProgress = $0 }
                ))
                .onChange(of: origin, initial: true) { transition.origin = origin }
        }
        .background {
            Color.black
                .opacity(0.3 * min(transition.progress, 1))
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .allowsHitTesting(transition.isOpen)
        .accessibilityHidden(!transition.isOpen)
    }
}

/// The large artwork, which starts out as the small one in the mini player.
private struct CoverEffect: ViewModifier {
    /// How large it is in the full player, compared to its place there.
    let scale: CGFloat

    @Environment(PlayerTransition.self) private var transition

    func body(content: Content) -> some View {
        let cover = transition.coverFrame
        let mini = transition.miniArtworkFrame.offsetBy(
            dx: transition.miniFrame.minX - transition.origin.x,
            // The whole card is lower by this much at the start.
            dy: transition.miniFrame.minY - transition.origin.y - transition.distance
        )
        let isMoving = !transition.reduceMotion && cover.width > 0 && mini.width > 0
        let rest = isMoving ? 1 - transition.progress : 0
        // The mini player's artwork always has its full size.
        let size = transition.reduceMotion ? scale : mix(1, scale, transition.progress)
        content
            .scaleEffect(size * (1 + rest * (isMoving ? mini.width / cover.width - 1 : 0)))
            .animation(transition.reduceMotion ? nil : Motion.swipe, value: scale)
            .offset(x: rest * (mini.midX - cover.midX), y: rest * (mini.midY - cover.midY))
            // Outside of the effects, so this is where the artwork ends up.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PlayerSpace.full)) } action: {
                transition.coverFrame = $0
            }
    }
}

private struct PlayerFade: ViewModifier {
    @Environment(PlayerTransition.self) private var transition

    func body(content: Content) -> some View {
        content.modifier(FadeEffect(progress: transition.reduceMotion ? 1 : transition.progress, start: 0.1, end: 0.5))
    }
}

/// The mini player, which fades as the full player grows over it.
private struct MiniPlayerEffect: ViewModifier {
    @Environment(PlayerTransition.self) private var transition

    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(PlayerSpace.mini))
            .modifier(FadeEffect(progress: transition.progress, start: 0.25, end: 0))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { transition.miniFrame = $0 }
    }
}

/// The mini player's artwork, which the full player's takes over from. One appears as the other fades, so that
/// there is always one to see.
private struct MiniArtworkEffect: ViewModifier {
    @Environment(PlayerTransition.self) private var transition

    func body(content: Content) -> some View {
        content.modifier(FadeEffect(progress: transition.reduceMotion ? 0 : transition.progress, start: 0.1, end: 0))
    }
}

enum PlayerSpace {
    case mini, full
}

extension View {
    /// Dragging this view moves between the mini and the full player.
    func dragsPlayer() -> some View { modifier(PlayerDrag()) }
    func playerCard() -> some View { modifier(PlayerCard()) }
    func playerCover(scale: CGFloat = 1) -> some View { modifier(CoverEffect(scale: scale)) }
    /// For everything on the full player that the mini player does not have.
    func fadesInWithPlayer() -> some View { modifier(PlayerFade()) }
    func miniArtworkEffect() -> some View { modifier(MiniArtworkEffect()) }
    func miniPlayerEffect() -> some View { modifier(MiniPlayerEffect()) }
}
