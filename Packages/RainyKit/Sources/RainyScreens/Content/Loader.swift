import Observation
import RainyAPI

/// What a screen shows of one answer of the server.
///
/// Content that was there once stays: neither loading again nor an error takes it away. Before the first answer, it can
/// be the one from last time, which gives way when the server says that there is no such thing.
@MainActor @Observable
public final class Loader<Value: Sendable> {
    public typealias Request = @MainActor () async throws(APIError) -> Value
    /// Finds what the server answered in an earlier run of the app.
    public typealias Last = @MainActor () async -> Value?

    public private(set) var value: Value?
    /// `value` is what `Last` found, and the server did not give another one yet.
    public private(set) var isFromLastTime = false
    /// Why the last try failed; nil again once one succeeds.
    public private(set) var error: APIError?
    public private(set) var isLoading = false

    /// What was asked for last. It is ahead of what is there while that failed.
    @ObservationIgnored private var wanted: (version: AnyHashable, last: Last?, request: Request)?
    /// What `value` belongs to; nil for one from last time.
    @ObservationIgnored private var version: AnyHashable?
    @ObservationIgnored private var attempts = 0

    public init() {}

    /// What to say about `value` while there is some.
    public var note: ContentNote? {
        ContentNote(isFromLastTime: isFromLastTime, error: error, isLoading: isLoading)
    }

    /// Loads, unless what is there belongs to this version. A version that failed is tried again.
    /// - Parameter last: Asked at the same time as the server, as long as there is nothing to show.
    public func update(to version: some Hashable, last: Last? = nil, _ request: @escaping Request) async {
        let version = AnyHashable(version)
        let isBack = version == self.version && version != wanted?.version
        wanted = (version, last, request)
        if isBack {
            // How the other version ends does not matter any more.
            attempts += 1
            (error, isLoading) = (nil, false)
        }
        guard version != self.version else { return }
        await load(version, request)
    }

    /// Asks again for what was asked last, or this once for something else in its place.
    public func reload(_ other: Request? = nil) async {
        if let wanted { await load(wanted.version, other ?? wanted.request) }
    }

    /// Shows what the server just took, before it is loaded again. An answer that is still on its way may be older and
    /// no longer counts, so whoever calls this also changes the version.
    /// - Parameter isFromLastTime: The server only took a change, and did not say what else is different.
    func replace(with value: Value, isFromLastTime: Bool = false) {
        attempts += 1
        (self.value, self.isFromLastTime, error, isLoading) = (value, isFromLastTime, nil, false)
    }

    private func load(_ version: AnyHashable, _ request: Request) async {
        attempts += 1
        let attempt = attempts
        isLoading = true
        async let last: Void = showLast(for: attempt)
        do {
            let value = try await request()
            guard attempt == attempts else { return }
            (self.value, isFromLastTime, error, self.version) = (value, false, nil, version)
        } catch {
            // Otherwise, the page of the error would be there for a moment.
            await last
            guard attempt == attempts else { return }
            if isFromLastTime, error.isRefusal { (value, isFromLastTime) = (nil, false) }
            if error != .canceled { self.error = error }
        }
        isLoading = false
    }

    private func showLast(for attempt: Int) async {
        guard value == nil, let last = await wanted?.last?(), attempt == attempts, value == nil else { return }
        (value, isFromLastTime) = (last, true)
    }
}
