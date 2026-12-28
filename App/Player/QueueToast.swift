import EphyraCore
import SwiftUI

/// Tells for a moment that songs were added to the queue, which is usually out of sight.
@MainActor @Observable
final class QueueToast {
    enum Message {
        case playingNext, addedToQueue

        var title: LocalizedStringResource {
            switch self {
            case .playingNext: "Playing Next"
            case .addedToQueue: "Added to Queue"
            }
        }

        var systemImage: String {
            switch self {
            case .playingNext: "text.line.first.and.arrowtriangle.forward"
            case .addedToQueue: "text.line.last.and.arrowtriangle.forward"
            }
        }
    }

    private(set) var message: Message?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ new: Message) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AccessibilityNotification.Announcement(String(localized: new.title)).post()
        withAnimation(Motion.tap) { message = new }
        // Another song starts the time again.
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.tap) { message = nil }
        }
    }
}

/// Shows the toast right above the mini player, wherever that is at the moment.
private struct QueueToastView: View {
    @Environment(QueueToast.self) private var toast
    @Environment(PlayerTransition.self) private var transition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            let mini = transition.miniFrame
            ZStack(alignment: .bottom) {
                if let message = toast.message {
                    Label { Text(message.title) } icon: { Image(systemName: message.systemImage) }
                        .font(.callout.weight(.semibold))
                        .contentTransition(.opacity)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .background(.regularMaterial, in: .rect(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                        .transition(.opacity.combined(with: .scale(reduceMotion ? 1 : 0.9, anchor: .bottom)))
                }
            }
            .frame(width: frame.width, height: max(mini.minY - frame.minY - 16, 0), alignment: .bottom)
            .offset(x: mini.midX - frame.midX)
        }
        .allowsHitTesting(false)
    }
}

private struct QueueMessages: ViewModifier {
    @Environment(Player.self) private var player

    func body(content: Content) -> some View {
        content
            .overlay { QueueToastView() }
            // Constant, because both buttons answer, which ends the question.
            .alert("Playing this will clear your queue.", isPresented: .constant(player.isAskingToClearQueue)) {
                Button("Clear Queue", role: .destructive) { player.clearQueueAndPlay() }
                Button("Cancel", role: .cancel) { player.keepQueue() }
            }
    }
}

extension View {
    /// Shows what was added to the queue, and asks before the queue is lost.
    func queueMessages() -> some View { modifier(QueueMessages()) }
}
