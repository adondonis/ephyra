import EphyraCore
import SwiftUI

/// Adds songs to the queue, for menus and swipes.
struct QueueButtons: View {
    let tracks: [Track]
    /// Only icons, in color, and in the order of Apple Music: the first one is at the edge of the screen.
    var isSwipe = false

    @Environment(Player.self) private var player
    @Environment(QueueToast.self) private var toast

    var body: some View {
        if isSwipe {
            addToQueue.tint(.orange)
            playNext.tint(.indigo)
        } else {
            playNext
            addToQueue
        }
    }

    private var playNext: some View {
        button("Play Next", message: .playingNext, action: player.playNext)
    }

    private var addToQueue: some View {
        button("Add to Queue", message: .addedToQueue, action: player.addToQueue)
    }

    private func button(
        _ title: LocalizedStringKey, message: QueueToast.Message, action: @escaping ([Track]) -> Void
    ) -> some View {
        Button {
            // Without a queue, the songs just start to play.
            let hasQueue = player.current != nil
            action(tracks)
            if hasQueue { toast.show(message) }
        } label: {
            // Swipes show the title of a label below its icon.
            if isSwipe {
                Image(systemName: message.systemImage)
            } else {
                Label(title, systemImage: message.systemImage)
            }
        }
        .accessibilityLabel(title)
    }
}

extension View {
    /// Swiping the row to the right adds its song to the queue, as in Apple Music. A full swipe adds it at the end,
    /// because the system always takes the button at the edge.
    /// Only works for rows of a `List`, and while there is a queue to add to.
    func swipesToQueue(_ track: Track?) -> some View {
        modifier(SwipesToQueue(track: track))
    }
}

private struct SwipesToQueue: ViewModifier {
    let track: Track?

    @Environment(Player.self) private var player

    func body(content: Content) -> some View {
        content.swipeActions(edge: .leading, allowsFullSwipe: true) {
            if let track, player.current != nil { QueueButtons(tracks: [track], isSwipe: true) }
        }
    }
}
