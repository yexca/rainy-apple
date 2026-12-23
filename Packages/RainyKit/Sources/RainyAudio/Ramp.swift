/// Where a fade gets the time from; tests have their own.
struct FadeTime {
    var now: @MainActor () -> ContinuousClock.Instant
    var sleep: @MainActor (Duration) async throws -> Void

    static let system = FadeTime(now: { .now }, sleep: { try await Task.sleep(for: $0) })
}

/// A value on its way to another one in a straight line.
struct Ramp {
    private var from: Float
    private(set) var target: Float
    private var begin: ContinuousClock.Instant
    private var duration: Duration = .zero

    init(_ value: Float) {
        from = value
        target = value
        begin = .now
    }

    mutating func move(to target: Float, over seconds: Double, at now: ContinuousClock.Instant) {
        from = value(at: now)
        self.target = target
        begin = now
        duration = .seconds(max(seconds, 0))
    }

    func value(at now: ContinuousClock.Instant) -> Float {
        guard !isFinished(at: now) else { return target }
        return from + (target - from) * Float(max((now - begin) / duration, 0))
    }

    func isFinished(at now: ContinuousClock.Instant) -> Bool { duration == .zero || now - begin >= duration }
}
