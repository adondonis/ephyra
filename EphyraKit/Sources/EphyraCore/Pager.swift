import Observation

/// Loads a long list one page at a time.
@MainActor @Observable
public final class Pager<Item: Sendable> {
    public private(set) var items: [Item] = []
    /// Where the next page starts, or nil when everything has loaded.
    public private(set) var nextOffset: Int? = 0
    public private(set) var failure: (any Error)?

    private let fetch: @Sendable (_ offset: Int) async throws -> Page<Item>
    private var isLoading = false

    public init(fetch: @escaping @Sendable (_ offset: Int) async throws -> Page<Item>) {
        self.fetch = fetch
    }

    public func loadMore() async {
        guard !isLoading, let offset = nextOffset else { return }
        isLoading = true
        failure = nil
        defer { isLoading = false }
        do {
            let page = try await fetch(offset)
            items += page.items
            nextOffset = page.nextOffset
        } catch {
            // Scrolling away cancels the load; scrolling back starts it again.
            guard !Task.isCancelled else { return }
            failure = error
        }
    }
}
