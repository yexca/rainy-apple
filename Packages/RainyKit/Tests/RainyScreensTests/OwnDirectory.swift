import Testing
@testable import KitSupport

/// Gives every test a `TestDirectory`, and removes it when the test is over. Only a few of them run at a time.
struct OwnDirectory: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else { return try await function() }
        try await Crowd.shared.admit {
            let directory = TestDirectory()
            defer { await directory.remove() }
            try await TestDirectory.$current.withValue(directory) { try await function() }
        }
    }
}

extension Trait where Self == OwnDirectory {
    static var ownDirectory: OwnDirectory { OwnDirectory() }
}
