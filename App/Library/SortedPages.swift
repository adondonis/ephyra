import EphyraCore
import SwiftUI

/// A long list with a menu for its order, and a search.
struct SortedPages<Order: CaseIterable & Hashable & Sendable, Item: Sendable, Content: View, Results: View>: View
where Order.AllCases: RandomAccessCollection {
    @Binding var order: Order
    let title: (Order) -> LocalizedStringKey
    let prompt: LocalizedStringKey
    let load: @Sendable (Order, _ offset: Int) async throws -> Page<Item>
    /// Gets the order that the list has, which can differ from the chosen one while that loads.
    @ViewBuilder let content: (Pager<Item>, Order) -> Content
    let search: @Sendable (_ text: String, _ offset: Int) async throws -> Page<Item>
    @ViewBuilder let results: (Pager<Item>) -> Results

    @State private var searchText = ""
    @State private var shown: (pager: Pager<Item>, order: Order)?

    var body: some View {
        SearchablePages(text: $searchText, prompt: prompt, search: search) {
            if let shown {
                content(shown.pager, shown.order)
                    // A new order starts at the top.
                    .id(shown.order)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } results: { results($0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Sort", systemImage: "line.3.horizontal.decrease") {
                    Picker("Sort By", selection: $order) {
                        ForEach(Order.allCases, id: \.self) { Text(title($0)) }
                    }
                }
                // Results come with the best match first.
                .disabled(!searchText.isEmpty)
            }
        }
        .task(id: order) {
            // Coming back from another page starts this again.
            guard shown?.order != order else { return }
            // The old list stays until the new one is there.
            let latest = Pager { [load, order] in try await load(order, $0) }
            await latest.loadMore()
            guard !Task.isCancelled else { return }
            shown = (latest, order)
        }
    }
}

/// The spacing of the library's lists, as in Apple Music.
enum LibraryMetrics {
    /// Leaves room for the bar of letters.
    static let margin: CGFloat = 20
    static let top: CGFloat = 10
    /// Between the buttons and the list.
    static let belowButtons: CGFloat = 28
    /// Between the last item of a letter and the next heading.
    static let aboveHeading: CGFloat = 28
    static let belowHeading: CGFloat = 5
}

extension View {
    /// A large title in line with the list below. The system's own would be closer to the edge.
    func libraryTitle(_ title: Text) -> some View {
        navigationTitle(title)
            .toolbarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .largeTitle) {
                    title
                        .font(.largeTitle.bold())
                        .lineLimit(1)
                        // The bar itself has a margin of 16.
                        .padding(.leading, LibraryMetrics.margin - 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

/// Play and Shuffle, side by side above a list of the library.
struct PlayButtons: View {
    /// What the player says the songs are from.
    let source: String
    let repository: any MusicRepository
    /// The songs for Play. Shuffle takes them from the whole library.
    let songs: () async throws -> [Track]

    @Environment(Player.self) private var player
    @State private var isLoading = false
    @State private var failure: String?

    var body: some View {
        HStack(spacing: 16) {
            button("Play", systemImage: "play.fill") {
                player.play(try await songs(), from: source)
            }
            button("Shuffle", systemImage: "shuffle") {
                player.shuffle(try await repository.randomTracks(limit: 500), from: source)
            }
        }
        // Not the default, with which a row of a list would press both.
        .buttonStyle(PressableStyle())
        .disabled(isLoading)
        .alert(
            "Could Not Play", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }
        ) {} message: {
            Text(failure ?? "")
        }
    }

    private func button(
        _ title: LocalizedStringKey, systemImage: String, action: @escaping () async throws -> Void
    ) -> some View {
        Button {
            isLoading = true
            Task {
                do {
                    try await action()
                } catch {
                    failure = errorMessage(for: error)
                }
                isLoading = false
            }
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
            }
            .labelIconToTitleSpacing(6)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.primary.opacity(0.1), in: .capsule)
        }
    }
}
