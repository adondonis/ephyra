import EphyraCore
import SwiftUI

/// The bar above the tabs while there is something to play. It shrinks into the tab bar when that is minimized.
struct MiniPlayer: View {
    @Environment(Player.self) private var player
    @Environment(PlayerTransition.self) private var transition
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let isInline = placement == .inline
        HStack(spacing: isInline ? 4 : 12) {
            Button(action: transition.open) {
                HStack(spacing: isInline ? 8 : 12) {
                    ArtworkView(artwork: player.current?.artwork, pixels: 150, cornerRadius: 6)
                        .frame(width: 32)
                        // The full player's artwork takes over from the same place.
                        .opacity(transition.isCovering && !transition.reduceMotion ? 0 : 1)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PlayerSpace.mini)) } action: {
                            transition.miniArtworkFrame = $0
                        }
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollingText(text: player.current?.title ?? "")
                            .font(.subheadline.weight(.semibold))
                        if player.failure != nil {
                            Text("Could Not Play")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else if let artist = player.current?.artist {
                            ScrollingText(text: artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the player")
            PlayPauseButton()
                .font(.title2)
                .frame(width: 44, height: 44)
            if !isInline {
                Button("Next", systemImage: "forward.fill", action: player.next)
                    .disabled(player.queue?.hasNext != true)
                    .frame(width: 44, height: 44)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PressableStyle())
        .padding(.leading, isInline ? 10 : 16)
        .padding(.trailing, isInline ? 4 : 8)
        // Fills the glass that the system draws, because the full player grows out of this frame.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dragsPlayer()
        .miniPlayerEffect()
        .allowsHitTesting(!transition.isOpen)
    }
}

struct PlayPauseButton: View {
    @Environment(Player.self) private var player

    var body: some View {
        Button(
            player.isPlaying ? "Pause" : "Play",
            systemImage: player.isPlaying ? "pause.fill" : "play.fill",
            action: player.togglePlaying
        )
        .contentTransition(.symbolEffect(.replace))
        .contentShape(.rect)
    }
}
