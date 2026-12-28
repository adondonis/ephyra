import EphyraCore
import SwiftUI

/// A bar without a knob. Dragging anywhere on it moves the position by the same distance.
struct PositionSlider: View {
    static let barHeight: CGFloat = 7

    /// In bits per second.
    let bitrate: Int?

    @Environment(Player.self) private var player
    /// Where the finger moved to. The player only follows once it lifts.
    @State private var dragged: TimeInterval?
    @State private var dragStart: TimeInterval?

    var body: some View {
        let position = min(dragged ?? player.position, player.duration)
        VStack(spacing: 6) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.25))
                    Rectangle().fill(.white.opacity(dragged == nil ? 0.65 : 1))
                        .frame(width: player.duration > 0 ? geometry.size.width * position / player.duration : 0)
                }
                .clipShape(.capsule)
                .frame(height: dragged == nil ? Self.barHeight : Self.barHeight * 1.7)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(drag(width: geometry.size.width))
            }
            .frame(height: 24)
            .animation(Motion.detail, value: dragged == nil)
            HStack {
                Text(Duration.seconds(Int(position)), format: .time(pattern: .minuteSecond))
                Spacer()
                Text(verbatim: "−\(Duration.seconds(Int(player.duration) - Int(position)).formatted(.time(pattern: .minuteSecond)))")
            }
            .monospacedDigit()
            .accessibilityHidden(true)
            .overlay {
                if let bitrate {
                    Text("\(Int((Double(bitrate) / 1000).rounded())) kbps")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { position }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1)) {
                Text("Position")
            }
            .accessibilityValue(spoken(position))
            if let bitrate {
                Text("\(Int((Double(bitrate) / 1000).rounded())) kbps")
            }
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? player.position
                dragStart = start
                let moved = value.translation.width / max(width, 1) * player.duration
                dragged = min(max(start + moved, 0), player.duration)
            }
            .onEnded { _ in
                if let dragged { player.seek(to: dragged) }
                dragged = nil
                dragStart = nil
            }
    }

    private func spoken(_ position: TimeInterval) -> String {
        Duration.seconds(position).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}
