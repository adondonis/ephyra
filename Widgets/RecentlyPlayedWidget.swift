import EphyraCore
import SwiftUI
import WidgetKit

@main
struct EphyraWidgets: WidgetBundle {
    var body: some Widget {
        RecentlyPlayedWidget()
    }
}

struct RecentlyPlayedWidget: Widget {
    private var families: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        // Xcode 26, which CI uses for its tests, does not know this one.
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        #endif
        return families
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecentlyPlayed", provider: RecentlyPlayedProvider()) { entry in
            RecentlyPlayedView(content: entry.content)
        }
        .configurationDisplayName("Recently Played")
        .description("Find all your recently played music, and see what’s currently playing.")
        .supportedFamilies(families)
        // The large ones have a header that goes to the edges.
        .contentMarginsDisabled()
    }
}

struct RecentlyPlayedEntry: TimelineEntry {
    let date: Date
    /// Nil if nobody is signed in.
    let content: WidgetContent?
}

/// Shows what the app wrote down last. The app asks for a new timeline whenever that changes.
struct RecentlyPlayedProvider: TimelineProvider {
    func placeholder(in context: Context) -> RecentlyPlayedEntry {
        RecentlyPlayedEntry(date: .now, content: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (RecentlyPlayedEntry) -> Void) {
        let content = WidgetStore.shared?.content()
        let isEmpty = content?.featured == nil
        completion(RecentlyPlayedEntry(date: .now, content: context.isPreview && isEmpty ? .sample : content))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RecentlyPlayedEntry>) -> Void) {
        let entry = RecentlyPlayedEntry(date: .now, content: WidgetStore.shared?.content())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

private extension WidgetContent {
    /// Made-up music, for the list of widgets before there is any other.
    static var sample: WidgetContent {
        let names = [
            "Paper Lanterns", "Northbound", "Slow Tide", "Glass Garden", "Second Winter", "Ember", "Quiet Machines",
        ]
        var content = WidgetContent(account: Account.ID(serverID: "sample", userID: "sample"))
        content.update(albums: names.map {
            Album(id: ItemID(serverID: "sample", itemID: $0), title: $0, artist: "The Examples", isFavorite: false)
        }, hasCurrent: false)
        return content
    }
}
