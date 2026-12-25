import RainyAPI
import RainyKit
import RainyModel
import RainyPlayer

/// What the pages show again while the server is away. Each request that is kept says so here or in the model of its
/// page. All others are only shown as long as the app runs; see `docs/offline.md`.
extension Loader {
    /// Loads an answer that this device keeps, and shows the one from last time until it is there.
    /// - Parameter read: Makes what the page shows out of either.
    func update<Answer>(
        to version: some Hashable, keeping endpoint: Endpoint<Answer>, from account: Account,
        _ read: @escaping @MainActor (Answer) -> Value
    ) async {
        await update(to: version, last: { await account.session.lastAnswer(to: endpoint).map(read) }) {
            () async throws(APIError) in read(try await account.send(endpoint, keptAs: endpoint))
        }
    }

    func update(to version: some Hashable, keeping endpoint: Endpoint<Value>, from account: Account) async {
        await update(to: version, keeping: endpoint, from: account) { $0 }
    }
}

// MARK: - Pages without a model

extension Account {
    /// Changes when the favorites that were loaded before may be out of date.
    public var favoritesVersion: some Hashable & Sendable { ListVersion(account: version, stars: stars.version) }

    /// Changes when the shows that were loaded before may be out of date. They tell how far the listener is.
    public var showsVersion: some Hashable & Sendable {
        ShowsVersion(account: version, progress: session.progress)
    }

    private struct ShowsVersion: Hashable {
        var account: Version
        var progress: ListeningProgress
    }
}

extension Loader<SearchResult> {
    public func loadFavorites(from account: Account) async {
        await update(to: account.favoritesVersion, keeping: .starred, from: account)
    }
}

extension Loader<ArtistDetail> {
    public func load(_ artist: Artist.ID, from account: Account) async {
        await update(to: account.version, keeping: .artist(artist), from: account)
    }
}

extension Loader<[ProgramShow]> {
    public func loadShows(from account: Account) async {
        await update(to: account.showsVersion, keeping: .programs, from: account)
    }
}

extension Loader<[RadioStation]> {
    /// The stations by name.
    public func loadStations(from account: Account) async {
        await update(to: account.version, keeping: .radios, from: account) { stations in
            stations.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

extension Loader<LyricSheet> {
    /// The lyrics of what plays; an empty sheet when there are none.
    public func load(_ entry: QueueEntry, from account: Account) async {
        await update(to: account.version, last: { await account.lastLyrics(of: entry) }) {
            () async throws(APIError) in try await account.lyrics(of: entry)
        }
    }
}

// MARK: - Long lists

extension PagedList {
    /// Keeps the first page, unless the listener typed something: such a list is hardly ever asked for again.
    fileprivate func load(
        _ query: Query, from account: Account,
        _ endpoint: @escaping @MainActor (Query, _ offset: Int, _ limit: Int) -> Endpoint<Page<Item>>,
        keptAs request: @escaping @MainActor (Query) -> Query
    ) async where Query: ListQuery {
        let first: @MainActor (Query) -> Endpoint<Page<Item>>? = { [pageSize] query in
            query.filter.text.isEmpty ? endpoint(request(query), 0, pageSize) : nil
        }
        await update(to: account.version(for: query), query: query, last: { query in
            guard let request = first(query) else { return nil }
            return await account.session.lastAnswer(to: request)
        }, { [pageSize] query, offset, limit throws(APIError) in
            let isFirst = offset == 0 && limit == pageSize
            return try await account.send(endpoint(query, offset, limit), keptAs: isFirst ? first(query) : nil)
        })
    }
}

extension PagedList<Album, AlbumQuery> {
    public func load(_ query: AlbumQuery, from account: Account) async {
        await load(query, from: account, { .albums($0, offset: $1, limit: $2) }, keptAs: \.withoutSeed)
    }
}

extension PagedList<Track, TrackQuery> {
    public func load(_ query: TrackQuery, from account: Account) async {
        await load(query, from: account, { .tracks($0, offset: $1, limit: $2) }, keptAs: { $0 })
    }
}

extension PagedList<Artist, ArtistQuery> {
    func load(_ query: ArtistQuery, from account: Account) async {
        await load(query, from: account, { .artists($0, offset: $1, limit: $2) }, keptAs: { $0 })
    }
}

private extension AlbumQuery {
    /// Each visit has a random order of its own. The last one stands for all of them.
    var withoutSeed: AlbumQuery {
        var query = self
        query.seed = nil
        return query
    }
}
