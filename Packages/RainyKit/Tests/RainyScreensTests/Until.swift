import Testing

/// Lets time pass until something is true.
@MainActor
func until(
    _ what: Comment? = nil,
    within limit: Duration = .seconds(30),
    _ condition: () -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        try #require(ContinuousClock.now < deadline, what, sourceLocation: sourceLocation)
        try await Task.sleep(for: .milliseconds(5))
    }
}
