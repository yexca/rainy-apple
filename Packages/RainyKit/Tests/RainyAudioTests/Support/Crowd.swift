import Testing

/// Lets only a few engines play at a time. They share the main actor with the tests, and on a crowded one the reports
/// come late.
struct Crowd: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else { return try await function() }
        await Self.door.enter()
        defer { await Self.door.leave() }
        try await function()
    }

    private static let door = Door(places: 8)

    private actor Door {
        private var places: Int
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(places: Int) { self.places = places }

        func enter() async {
            if places > 0 { places -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
        }

        func leave() {
            if waiting.isEmpty { places += 1 } else { waiting.removeFirst().resume() }
        }
    }
}

extension Trait where Self == Crowd {
    static var uncrowded: Crowd { Crowd() }
}
