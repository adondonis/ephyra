import AppIntents
import EphyraCore
import Foundation

/// Stands for the intent of the same name in the app, which does the work. iOS runs that one, because of
/// `AudioPlaybackIntent`.
struct WidgetPlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause from a Widget"
    static let isDiscoverable = false

    /// The URL of a `WidgetAction`.
    @Parameter(title: "Action") var action: String

    init() {}

    init(_ action: WidgetAction) {
        self.action = action.url.absoluteString
    }

    func perform() async throws -> some IntentResult { .result() }

    /// Whether iOS can find the intent. Only Xcode writes the list of intents that this needs, so builds with xtool open
    /// the app instead.
    static let isAvailable = Bundle.main.url(forResource: "Metadata", withExtension: "appintents") != nil
}
