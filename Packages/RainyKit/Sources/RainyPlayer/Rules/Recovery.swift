import Foundation

/// The current entry stopped by itself or cannot start, and the server is asked whether it is there.
struct Recovery: Equatable {
    enum Cause: Equatable {
        /// No answer, or the stream broke off.
        case broken
        /// No data for too long.
        case silent
        /// The answer was that there is nothing to play. A proxy says the same for a server that is down.
        case refused
        /// It was known before that the server does not answer.
        case offline

        /// How often an entry is loaded again at one position while the server answers.
        var retries: Int {
            switch self {
            case .broken: 1
            case .silent: 3
            case .refused, .offline: 0
            }
        }
    }

    let cause: Cause
    /// Uptime until which no other entry takes the place of this one.
    let patience: TimeInterval
    /// How many questions in a row the server did not answer.
    var unanswered = 0
    /// Uptime of the next question.
    var asksAt: TimeInterval?

    /// 1, 2, 4, 8 and then 15 seconds, each up to half shorter, so that devices do not all ask at once.
    static func delay(after unanswered: Int, using random: inout some RandomNumberGenerator) -> TimeInterval {
        let longest = min(15, pow(2, Double(min(unanswered, 4))))
        return Double.random(in: longest / 2...longest, using: &random)
    }
}

/// Counts how often an entry was loaded again around one position.
struct Retries: Equatable {
    private var spot: TimeInterval?
    private var count = 0

    /// Takes one more try, or returns false when there are none left.
    mutating func take(at position: TimeInterval, limit: Int) -> Bool {
        if spot.map({ abs(position - $0) >= 10 }) ?? true {
            spot = position
            count = 0
        }
        guard count < limit else { return false }
        count += 1
        return true
    }
}
