import SwiftUI

extension EnvironmentValues {
    /// For what is covered by something else.
    @Entry var pausesScrollingText = false
}

/// One line that slowly scrolls past if it does not fit.
struct ScrollingText: View {
    let text: String

    @Environment(\.pausesScrollingText) private var isPaused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var width: CGFloat = 0

    private static let gap: CGFloat = 40
    private static let pointsPerSecond: CGFloat = 30

    var body: some View {
        let scrolls = textWidth > width + 0.5 && width > 0 && !isPaused && !reduceMotion
        let distance = textWidth + Self.gap
        // Sets the size. Cut off with dots whenever nothing scrolls.
        Text(text)
            .lineLimit(1)
            // Clear rather than hidden, so that VoiceOver still reads it.
            .foregroundStyle(scrolls ? AnyShapeStyle(.clear) : AnyShapeStyle(.foreground))
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .background {
                Text(text)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { textWidth = $0 }
                    .hidden()
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .leading) {
                if scrolls {
                    HStack(spacing: Self.gap) {
                        Text(text)
                        Text(text)
                    }
                    .fixedSize()
                    .keyframeAnimator(initialValue: 0, repeating: true) { content, offset in
                        content.offset(x: offset)
                    } keyframes: { _ in
                        LinearKeyframe(0, duration: 2)
                        LinearKeyframe(-distance, duration: distance / Self.pointsPerSecond)
                    }
                    // Starts over for another song.
                    .id(text)
                    .accessibilityHidden(true)
                }
            }
            .clipped()
    }
}
