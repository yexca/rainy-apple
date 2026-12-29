@testable import RainyKit

extension Downloads {
    /// Nobody asks the server for anything small.
    var isIdle: Bool { checkWork == nil && detailWork == nil && loudnessWork == nil }

    /// Everything that was on its way has failed, and nothing begins before time passes. A test waits for this before
    /// the server is back: what fails after that makes everything wait again, for a time that nobody lets pass.
    var hasGivenUp: Bool { isWaiting && running.isEmpty && isIdle }
}
