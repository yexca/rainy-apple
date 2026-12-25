/// The seeds of the covers that gave a window its colors. Each cover is looked at once.
@MainActor
public final class CoverSeedsCache {
    private var known: [String: CoverSeeds] = [:]
    private var asked: [String: Task<CoverSeeds?, Never>] = [:]

    public init() {}

    /// What is known already.
    public subscript(cover: String) -> CoverSeeds? { known[cover] }

    /// - Parameter look: Looks at the cover. It goes on when nobody waits any more: the listener may come back to it.
    /// - Returns: nil when there is no picture now. The next one who asks tries again.
    public func seeds(
        of cover: String, _ look: @escaping @MainActor () async -> CoverSeeds?
    ) async -> CoverSeeds? {
        if let seeds = known[cover] { return seeds }
        if let task = asked[cover] { return await task.value }
        let task = Task { await look() }
        asked[cover] = task
        let seeds = await task.value
        asked[cover] = nil
        known[cover] = seeds
        return seeds
    }
}
