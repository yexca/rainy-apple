import Observation
import RainyAPI

/// What a screen shows of one answer of the server.
///
/// Content that was there once stays: neither loading again nor an error takes it away.
@MainActor @Observable
public final class Loader<Value: Sendable> {
    public typealias Request = @MainActor () async throws(APIError) -> Value

    public private(set) var value: Value?
    /// Why the last try failed; nil again once one succeeds.
    public private(set) var error: APIError?
    public private(set) var isLoading = false

    /// What was asked for last. It is ahead of what is there while that failed.
    @ObservationIgnored private var wanted: (version: AnyHashable, request: Request)?
    /// What `value` belongs to.
    @ObservationIgnored private var version: AnyHashable?
    @ObservationIgnored private var attempts = 0

    public init() {}

    /// Loads, unless what is there belongs to this version. A version that failed is tried again.
    public func update(to version: some Hashable, _ request: @escaping Request) async {
        let version = AnyHashable(version)
        wanted = (version, request)
        guard version != self.version else { return }
        await load(version, request)
    }

    /// Asks again for what was asked last, or this once for something else in its place.
    public func reload(_ other: Request? = nil) async {
        if let wanted { await load(wanted.version, other ?? wanted.request) }
    }

    private func load(_ version: AnyHashable, _ request: Request) async {
        attempts += 1
        let attempt = attempts
        isLoading = true
        do {
            let value = try await request()
            guard attempt == attempts else { return }
            (self.value, error, self.version) = (value, nil, version)
        } catch {
            guard attempt == attempts else { return }
            if error != .canceled { self.error = error }
        }
        isLoading = false
    }
}
