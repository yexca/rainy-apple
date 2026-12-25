import Foundation
import Observation

/// The mascot in the corner of a window: what she does, and what she says. She has no clock of her own. Whoever shows
/// her passes the time in, and calls `update(at:)` when it is `nextChange`.
@MainActor @Observable
public final class Companion {
    public enum Pose: CaseIterable, Sendable { case waving, listening, asleep }

    public enum Line: Equatable, Sendable {
        case listening(title: String)
        case asleep
        // What she says while she waits.
        case whatToPlay, rainyDays, yourLibrary
        /// Only true where Space plays and pauses.
        case spaceKey
    }

    /// How long nothing plays until she falls asleep, in seconds.
    static let patience: TimeInterval = 120
    /// How long a line can be read, in seconds.
    static let lineDuration: TimeInterval = 4

    public private(set) var pose = Pose.waving
    /// nil while she is silent.
    public private(set) var line: Line?
    /// When there is something to update; nil when time alone changes nothing.
    public private(set) var nextChange: Date?

    /// nil while something plays, and before she knows.
    @ObservationIgnored private var quietSince: Date?
    @ObservationIgnored private var lineEnd: Date?

    public init() {}

    /// Tells her whether something plays. Telling her the same again changes nothing.
    public func follow(isPlaying: Bool, at now: Date) {
        if isPlaying {
            quietSince = nil
            pose = .listening
        } else if quietSince == nil {
            quietSince = now
            pose = .waving
        }
        update(at: now)
    }

    /// She says something about what she does. While she waits, it is not what she says already.
    /// - Parameter title: What is in the player, playing or paused.
    public func speak(about title: String?, hasSpaceKey: Bool, at now: Date) {
        var generator = SystemRandomNumberGenerator()
        speak(about: title, hasSpaceKey: hasSpaceKey, at: now, using: &generator)
    }

    func speak(
        about title: String?, hasSpaceKey: Bool, at now: Date, using generator: inout some RandomNumberGenerator
    ) {
        update(at: now)
        switch pose {
        case .listening: line = title.map { .listening(title: $0) }
        case .asleep: line = .asleep
        case .waving:
            // Without a song, there is nothing that the key would play.
            var lines = [Line.whatToPlay, .rainyDays, .yourLibrary]
            if hasSpaceKey, title != nil { lines.append(.spaceKey) }
            line = lines.filter { $0 != line }.randomElement(using: &generator)
        }
        lineEnd = line == nil ? nil : now + Self.lineDuration
        update(at: now)
    }

    public func update(at now: Date) {
        if let lineEnd, lineEnd <= now { (line, self.lineEnd) = (nil, nil) }
        let sleep = pose == .waving ? quietSince.map { $0 + Self.patience } : nil
        if let sleep, sleep <= now { pose = .asleep }
        nextChange = [lineEnd, pose == .waving ? sleep : nil].compactMap(\.self).min()
    }
}

extension Account {
    /// The listener hid her where she stands. Says where she comes back.
    public func companionWasHidden() { say(.companionHidden) }
}
