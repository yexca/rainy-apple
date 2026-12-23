import Foundation
import Observation
import RainyModel

/// The name of a playlist and what else is said about it, while the listener changes it.
@MainActor @Observable
public final class PlaylistForm: Identifiable {
    public enum Problem: Equatable, Sendable {
        case missing
        case tooLong(limit: Int)
    }

    /// Only what the listener changed. The rest may be different on the server by now.
    struct Changes: Equatable {
        var name: String?
        var comment: String?
        var isPublic: Bool?
    }

    public var name: String
    public var comment: String
    public var isPublic: Bool
    public internal(set) var isSaving = false

    public let model: PlaylistModel
    private let playlist: Playlist

    init(_ playlist: Playlist, of model: PlaylistModel) {
        (self.playlist, self.model) = (playlist, model)
        (name, comment, isPublic) = (playlist.name, playlist.comment, playlist.public)
    }

    public var nameProblem: Problem? { name.trimmed.isEmpty ? .missing : Self.problem(name, limit: 200) }
    public var commentProblem: Problem? { Self.problem(comment, limit: 2000) }
    public var isValid: Bool { nameProblem == nil && commentProblem == nil }
    public var isChanged: Bool { changes != nil }

    /// nil when there is nothing to send.
    var changes: Changes? {
        let changes = Changes(
            name: name.trimmed == playlist.name ? nil : name.trimmed,
            comment: comment.trimmed == playlist.comment ? nil : comment.trimmed,
            isPublic: isPublic == playlist.public ? nil : isPublic
        )
        return changes == Changes() ? nil : changes
    }

    /// The server counts code points, of which one character can have several.
    private static func problem(_ text: String, limit: Int) -> Problem? {
        text.trimmed.unicodeScalars.count > limit ? .tooLong(limit: limit) : nil
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
