import SwiftUI

/// The app's animations, after Apple's "Designing Fluid Interfaces" (WWDC18) and "Animate with springs" (WWDC23).
/// All are springs, so an interrupted animation carries on with the speed it had.
enum Motion {
    /// After a tap. No bounce, because a tap has no momentum.
    static let tap = Animation.spring(duration: 0.35, bounce: 0)
    /// The full player after a finger lets go of it. It crosses the whole screen, so a short spring would shoot off much
    /// faster than the finger. This one starts softly, and its little bounce keeps the end from dragging on.
    static let release = Animation.spring(duration: 0.6, bounce: 0.15)
    /// Slightly bouncy, for artwork that grows and shrinks.
    static let swipe = Animation.spring(duration: 0.35, bounce: 0.2)
    /// While a finger is dragging.
    static let tracking = Animation.interactiveSpring
    /// Small changes in place, such as an icon or a color.
    static let detail = Animation.spring(duration: 0.2, bounce: 0)
    /// Something that is in the way of a larger movement hides first, and is back as that comes to rest.
    static let hide = Animation.easeOut(duration: 0.1)
    static let reappear = Animation.easeOut(duration: 0.2).delay(0.15)
}

/// Shrinks a little at once when touched, and springs back.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        Pressable(configuration: configuration, scale: scale)
    }

    private struct Pressable: View {
        let configuration: Configuration
        let scale: CGFloat

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let isPressed = configuration.isPressed
            configuration.label
                .opacity(!isEnabled ? 0.35 : isPressed ? 0.7 : 1)
                .scaleEffect(isPressed && !reduceMotion ? scale : 1)
                .animation(isPressed ? .spring(duration: 0.15) : Motion.detail, value: isPressed)
        }
    }
}
