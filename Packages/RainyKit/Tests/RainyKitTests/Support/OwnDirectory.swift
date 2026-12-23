import Testing
@testable import KitSupport

/// Gives every test a `TestDirectory`, and removes it when the test is over.
struct OwnDirectory: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else { return try await function() }
        let directory = TestDirectory()
        do {
            try await TestDirectory.$current.withValue(directory) { try await function() }
        } catch {
            await directory.remove()
            throw error
        }
        await directory.remove()
    }
}

extension Trait where Self == OwnDirectory {
    static var ownDirectory: OwnDirectory { OwnDirectory() }
}
