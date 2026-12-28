import Observation

/// Loads a long list one page at a time.
@MainActor @Observable
public final class Pager<Item: Sendable> {
    public private(set) var items: [Item] = []
    /// Where the next page starts, or nil when everything has loaded.
    public private(set) var nextOffset: Int? = 0
    public private(set) var failure: (any Error)?

    /// Everything has loaded, and there is nothing.
    public var isEmpty: Bool { items.isEmpty && nextOffset == nil }

    private let fetch: @Sendable (_ offset: Int) async throws -> Page<Item>
    @ObservationIgnored private var loading: Task<Void, Never>?

    public init(fetch: @escaping @Sendable (_ offset: Int) async throws -> Page<Item>) {
        self.fetch = fetch
    }

    /// Joins a load that is already running. Scrolling away does not cancel it.
    public func loadMore() async {
        if let loading { return await loading.value }
        guard let offset = nextOffset else { return }
        failure = nil
        let task = Task {
            do {
                let page = try await fetch(offset)
                items += page.items
                nextOffset = page.nextOffset
            } catch {
                failure = error
            }
            loading = nil
        }
        loading = task
        await task.value
    }

    /// Stops early if a page fails.
    public func loadAll() async {
        repeat {
            await loadMore()
        } while nextOffset != nil && failure == nil && !Task.isCancelled
    }
}
