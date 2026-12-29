import Testing
@testable import KitSupport

/// Lets only a few engines play at a time. On a crowded main actor their reports come late.
struct Uncrowded: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else { return try await function() }
        try await Crowd.shared.admit(function)
    }
}

extension Trait where Self == Uncrowded {
    static var uncrowded: Uncrowded { Uncrowded() }
}
