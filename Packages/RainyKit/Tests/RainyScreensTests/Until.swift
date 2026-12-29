import Testing
@testable import KitSupport

/// Lets time pass until something is true.
@MainActor
func until(
    _ what: Comment? = nil,
    within limit: Duration = .seconds(30),
    _ condition: () -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    var patience = Patience(limit)
    while !condition() {
        let isEarly = patience.lasts()
        try #require(isEarly, what, sourceLocation: sourceLocation)
        try await Task.sleep(for: .milliseconds(5))
    }
}
