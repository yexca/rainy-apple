import Testing
@testable import KitSupport

struct PatienceTests {
    private let start = ContinuousClock.now

    /// How often a test looks, every 50 milliseconds from then on, before it gives up.
    private func looks(_ patience: consuming Patience, from: ContinuousClock.Instant) -> Int {
        var count = 0
        while count < 100, patience.lasts(at: from + .milliseconds(50) * (count + 1)) { count += 1 }
        return count
    }

    @Test func `a wait ends after its limit`() {
        #expect(looks(Patience(.seconds(1), from: start), from: start) == 19)
    }

    @Test func `a machine that stands still does not use up a wait`() {
        var patience = Patience(.seconds(1), from: start)
        let isEarly = patience.lasts(at: start + .seconds(30))
        #expect(isEarly)
        #expect(looks(patience, from: start + .seconds(30)) == 17)
    }
}
