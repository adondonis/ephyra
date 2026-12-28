import AppIntents
import EphyraCore
import Foundation

/// What a button in a widget does, without opening the app.
///
/// The widgets have a type with the same name and parameter. iOS runs this one, because of `AudioPlaybackIntent`.
struct WidgetPlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause from a Widget"
    static let isDiscoverable = false

    /// The URL of a `WidgetAction`.
    @Parameter(title: "Action") var action: String

    @MainActor
    func perform() async throws -> some IntentResult {
        if let action = URL(string: action).flatMap(WidgetAction.init) {
            try await AppModel.shared.perform(action)
        }
        return .result()
    }
}
