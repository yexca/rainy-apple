/// How long a test waits for something before it fails.
///
/// The runner of the CI can stand still for more than 20 seconds. Nothing that a test waits for can happen in that
/// time, so the time between two looks counts only up to `Patience.longestLook`.
struct Patience {
    static let longestLook = Duration.milliseconds(100)

    private var left: Duration
    private var looked: ContinuousClock.Instant

    init(_ limit: Duration, from now: ContinuousClock.Instant = .now) {
        (left, looked) = (limit, now)
    }

    /// Ask at each look. False once the time is over.
    mutating func lasts(at now: ContinuousClock.Instant = .now) -> Bool {
        left -= min(now - looked, Self.longestLook)
        looked = now
        return left > .zero
    }
}
