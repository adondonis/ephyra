import EphyraCore
import SwiftUI

/// Options in a row, then the songs to come, which can be dragged into another order. The history is above them.
struct QueueList: View {
    /// Where the player itself has buttons to shuffle and repeat.
    var showsOnlyAutoplay = false

    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if !showsOnlyAutoplay {
                    ShuffleButton(isPill: true)
                    RepeatButton(isPill: true)
                }
                PlayerToggle(title: "Autoplay", systemImage: "infinity", isOn: player.isAutoplayOn, isPill: true) {
                    player.setAutoplay(!player.isAutoplayOn)
                }
            }
            .font(.body.weight(.semibold))
            .padding(.top, 8)
            if let queue = player.queue, !queue.upNext.isEmpty || !player.history.isEmpty {
                QueueTable(queue: queue, history: player.history)
                    .fadingEdges(top: 12, bottom: 70)
            } else {
                ContentUnavailableView("Nothing Up Next", systemImage: "list.bullet")
            }
        }
    }
}

struct ShuffleButton: View {
    var isPill = false

    @Environment(Player.self) private var player

    var body: some View {
        let isOn = player.queue?.isShuffled == true
        PlayerToggle(title: "Shuffle", systemImage: "shuffle", isOn: isOn, isPill: isPill) {
            player.setShuffled(!isOn)
        }
    }
}

/// Goes from off to all, then one.
struct RepeatButton: View {
    var isPill = false

    @Environment(Player.self) private var player

    var body: some View {
        let mode = player.queue?.repeatMode ?? .off
        let next: RepeatMode = switch mode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        PlayerToggle(
            title: "Repeat", systemImage: mode == .one ? "repeat.1" : "repeat", isOn: mode != .off, isPill: isPill
        ) { player.setRepeatMode(next) }
            .accessibilityValue(mode == .off ? "Off" : mode == .all ? "All" : "One")
    }
}

/// An icon that turns dark on a light background while its option is on.
struct PlayerToggle: View {
    let title: LocalizedStringKey
    let systemImage: String
    let isOn: Bool
    /// A pill fills the width it is given and keeps its shape visible while off.
    var isPill = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isOn ? .black.opacity(0.75) : .white.opacity(isPill ? 1 : 0.6))
                .frame(maxWidth: isPill ? .infinity : 40, minHeight: 40)
                .background(.white.opacity(isOn ? 0.55 : isPill ? 0.1 : 0), in: .capsule)
                .contentShape(.capsule)
                .animation(Motion.detail, value: isOn)
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension View {
    /// Lets scrolling content disappear softly instead of being cut off.
    func fadingEdges(top: CGFloat, bottom: CGFloat) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: top)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: bottom)
            }
        }
    }
}
