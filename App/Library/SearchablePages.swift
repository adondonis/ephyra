import EphyraCore
import SwiftUI

extension View {
    /// A search field below the title. It moves out of the way on the way down, and is back at the top of the list.
    func librarySearch(text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        searchable(text: text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: prompt)
            .autocorrectionDisabled()
    }
}

/// A list of the library with a search field. The server searches, because only part of the list may have loaded.
struct SearchablePages<Item: Sendable, Content: View, Results: View>: View {
    @Binding var text: String
    let prompt: LocalizedStringKey
    let search: @Sendable (_ text: String, _ offset: Int) async throws -> Page<Item>
    /// Shown without a search. Goes away during one, so what it has loaded has to be kept outside of it.
    @ViewBuilder let content: Content
    @ViewBuilder let results: (Pager<Item>) -> Results

    /// Together with the text they are for.
    @State private var found: (text: String, pager: Pager<Item>)?

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            if query.isEmpty {
                content
            } else if let found {
                // Older results stay on screen while typing.
                if found.pager.isEmpty {
                    ContentUnavailableView.search(text: found.text)
                } else {
                    results(found.pager)
                        // New results start at the top.
                        .id(found.text)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .librarySearch(text: $text, prompt: prompt)
        .task(id: query) {
            let query = query
            // Coming back from another page starts this again.
            guard !query.isEmpty, found?.text != query else {
                if query.isEmpty { found = nil }
                return
            }
            // Waits for a pause in the typing.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let latest = Pager { [search] in try await search(query, $0) }
            await latest.loadMore()
            guard !Task.isCancelled else { return }
            found = (query, latest)
        }
    }
}
