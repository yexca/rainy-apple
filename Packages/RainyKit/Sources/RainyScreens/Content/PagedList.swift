import Observation
import RainyAPI
import RainyModel

/// A long list of the server, loaded page by page as the listener scrolls. Like a `Loader`, it can begin with what was
/// there last time, which is its first page.
@MainActor @Observable
public final class PagedList<Item: Identifiable & Decodable & Sendable, Query: Hashable & Sendable>
where Item.ID: Sendable {
    public typealias Request = @MainActor (Query, _ offset: Int, _ limit: Int) async throws(APIError) -> Page<Item>
    /// Finds what the server answered in an earlier run of the app when it was asked for the first page.
    public typealias Last = @MainActor (Query) async -> Page<Item>?

    public private(set) var items: [Item] = []
    /// How many the server has; nil before the first answer.
    public private(set) var total: Int?
    /// Why the last try failed; nil again once one succeeds.
    public private(set) var error: APIError?
    public private(set) var isLoading = false

    /// What `items` belong to; nil before the first answer. While another query is on its way, it is still the old one.
    public var query: Query? { key?.query }

    public var hasMore: Bool { total.map { loadedCount < $0 } ?? false }

    /// `items` are what `Last` found, and the server did not give others yet.
    public var isFromLastTime: Bool { key.map { $0.version == nil } ?? false }

    /// What to say about `items` while there is some.
    public var note: ContentNote? {
        ContentNote(isFromLastTime: isFromLastTime, error: error, isLoading: isLoading)
    }

    private struct Key: Hashable {
        var query: Query
        /// nil for a list from last time.
        var version: AnyHashable?
    }

    let pageSize: Int
    /// What the server sends at most.
    private static var limit: Int { 1000 }
    /// `items` can hold fewer: a song that moved to the next page in the meantime comes twice.
    private var loadedCount = 0

    @ObservationIgnored private var request: Request?
    @ObservationIgnored private var last: Last?
    private var key: Key?
    @ObservationIgnored private var wanted: Key?
    /// The listener reached the end, and the next page is not there yet.
    @ObservationIgnored private var isMoreWanted = false
    @ObservationIgnored private var attempts = 0

    public init(pageSize: Int = 100) { self.pageSize = pageSize }

    /// Loads the start of the list, unless what is there belongs to this query and version. After a change of the
    /// library, the list comes back as long as it was.
    /// - Parameter last: Asked at the same time as the server, as long as nothing of this query is there.
    public func update(
        to version: some Hashable, query: Query, last: Last? = nil, _ request: @escaping Request
    ) async {
        (self.request, self.last) = (request, last)
        let key = Key(query: query, version: version)
        let isBack = key == self.key && key != wanted
        wanted = key
        if isBack { return await stay() }
        guard key != self.key else { return }
        await load(key)
    }

    /// Asks again for the list as it is.
    public func reload() async {
        if let wanted { await load(wanted) }
    }

    /// Loads the next page when the item is among the last ones.
    public func appeared(_ item: Item) async {
        guard error == nil, items.suffix(pageSize / 3).contains(where: { $0.id == item.id }) else { return }
        await loadMore()
    }

    public func loadMore() async {
        guard hasMore, let key, let request else { return }
        isMoreWanted = true
        // This page is on its way already, or the list loads again and the page comes after that.
        guard !isLoading else { return }
        // The library may be another one by now, and the next page would not fit.
        if isFromLastTime { return await reload() }
        await run { () async throws(APIError) in
            let page = try await request(key.query, self.loadedCount, self.pageSize)
            return {
                self.isMoreWanted = false
                self.append(page.items)
                // A list that became shorter would be asked for forever.
                self.total = page.items.isEmpty ? self.loadedCount : page.total
            }
        }
    }

    /// The part of the list to queue when the listener plays one of its items: up to `count` items with some before
    /// it, also ones that are not on the screen yet.
    public func stretch(around index: Int, count: Int = 1000) async -> (items: [Item], index: Int) {
        // By the time the server answers, the list can be another one.
        let chosen = items[index].id
        let start = index < count / 2 ? 0 : index - count / 2
        let loaded = (Array(items.dropFirst(start).prefix(count)), index - start)
        guard hasMore, items.count < start + count, let key, let request,
              let page = try? await request(key.query, start, count),
              let found = page.items.firstIndex(where: { $0.id == chosen })
        else { return loaded }
        return (page.items, found)
    }

    /// The listener went back to the list that is there. How the other one ends does not matter any more.
    private func stay() async {
        attempts += 1
        (error, isLoading) = (nil, false)
        if isMoreWanted { await loadMore() }
    }

    private func load(_ key: Key) async {
        guard let request else { return }
        // Another query is another list, which starts at its top.
        let isSameList = key.query == self.key?.query
        let count = isSameList ? max(pageSize, loadedCount) : pageSize
        await run(orShowLastOf: isSameList ? nil : key.query) { () async throws(APIError) in
            var pages: [Item] = []
            var total = 0
            repeat {
                // The first page is always the same request, so that the last answer to it is a new one.
                let limit = pages.isEmpty ? self.pageSize : min(Self.limit, count - pages.count)
                let page = try await request(key.query, pages.count, limit)
                pages += page.items
                total = page.items.isEmpty ? pages.count : page.total
            } while pages.count < min(count, total)
            return {
                // The end that was reached is the one of another list, unless this one was there from last time.
                if key.query != self.key?.query { self.isMoreWanted = false }
                (self.items, self.loadedCount) = ([], 0)
                self.append(pages)
                (self.total, self.key) = (total, key)
            }
        }
        if isMoreWanted { await loadMore() }
    }

    private func showLast(of query: Query?, for attempt: Int) async {
        guard let query, let page = await last?(query), attempt == attempts, self.query != query else { return }
        (items, loadedCount) = ([], 0)
        append(page.items)
        (total, key) = (page.total, Key(query: query, version: nil))
        isMoreWanted = false
    }

    /// The last call wins. What it found is only applied when no other one began in the meantime, and not when the
    /// listener went back to the list that is there.
    /// - Parameter query: The list that is shown from last time until then.
    private func run(orShowLastOf query: Query? = nil, _ work: () async throws(APIError) -> (() -> Void)) async {
        attempts += 1
        let attempt = attempts
        isLoading = true
        async let last: Void = showLast(of: query, for: attempt)
        do {
            let apply = try await work()
            guard attempt == attempts else { return }
            if !Task.isCancelled {
                apply()
                error = nil
            }
        } catch {
            // Otherwise, the page of the error would be there for a moment.
            await last
            guard attempt == attempts else { return }
            isMoreWanted = false
            if isFromLastTime, error.isRefusal { (items, loadedCount, total, key) = ([], 0, nil, nil) }
            if error != .canceled { self.error = error }
        }
        isLoading = false
    }

    private func append(_ page: [Item]) {
        loadedCount += page.count
        var known = Set(items.map(\.id))
        items += page.filter { known.insert($0.id).inserted }
    }
}
