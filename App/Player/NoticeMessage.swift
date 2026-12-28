import RainyPlayer
import RainyScreens
import SwiftUI

/// A notice of the player or of the account in words.
struct NoticeMessage: Identifiable {
    struct Action {
        let title: LocalizedStringResource
        let perform: () -> Void
    }

    let id: AnyHashable
    let symbol: String
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    var action: Action?
    let dismiss: () -> Void

    /// What matters most comes first; nil when there is nothing to say.
    init?(_ account: Account) {
        let player = account.player
        let notices = player.notices
        if let failure = notices.failure, let message = Self(failure, player) {
            self = message
        } else if let offer = notices.serverQueue {
            self.init(
                id: "queue", symbol: "arrow.triangle.2.circlepath",
                title: "You played something else on another device",
                detail: "\(offer.current.title)",
                action: Action(title: "Switch") { player.takeServerQueue() },
                dismiss: { player.dismiss(.serverQueue) }
            )
        } else if let notice = account.notice {
            self.init(notice, account)
        } else if let songs = notices.leftOut {
            self.init(
                id: songs.id, symbol: "forward.end.alt",
                title: Self.title(of: songs, minutes: player.settings.longTrackMinutes),
                action: Action(title: "Undo") { player.putBackLeftOutSongs() },
                dismiss: { player.dismiss(.leftOut) }
            )
        } else if let stop = notices.stop {
            self.init(
                id: "stop", symbol: "moon.zzz",
                title: stop == .sleep ? "The sleep timer stopped playback" : "Playback stopped because you were away",
                action: Action(title: "Resume") { player.play() },
                dismiss: { player.dismiss(.stop) }
            )
        } else {
            return nil
        }
    }

    private init(
        id: AnyHashable, symbol: String, title: LocalizedStringResource, detail: LocalizedStringResource? = nil,
        action: Action? = nil, dismiss: @escaping () -> Void
    ) {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.action = action
        self.dismiss = dismiss
    }

    /// nil when the session is over, which has a screen of its own.
    private init?(_ failure: PlaybackFailure, _ player: PlayerStore) {
        let entry: QueueEntry, detail: LocalizedStringResource
        switch failure.outcome {
        case .skipped(let skipped): (entry, detail) = (skipped, "Skipping to the next song.")
        case .needsConnection(let skipped):
            (entry, detail) = (skipped, "There’s no connection. Skipping to a song that can play.")
        case .paused(let paused): (entry, detail) = (paused, "Playback stopped.")
        case .signedOut: return nil
        }
        self.init(
            id: failure.id, symbol: "exclamationmark.triangle", title: "Can’t play “\(entry.title)”",
            detail: detail,
            dismiss: { player.dismiss(.failure) }
        )
    }

    private init(_ notice: Notice, _ account: Account) {
        let symbol: String, title: LocalizedStringResource, detail: LocalizedStringResource?
        switch notice.kind {
        case .playingNext:
            (symbol, title, detail) = ("text.line.first.and.arrowtriangle.forward", "Plays next", nil)
        case .addedToQueue:
            (symbol, title, detail) = ("text.line.last.and.arrowtriangle.forward", "Added to the queue", nil)
        case .addedToPlaylist(let name): (symbol, title, detail) = ("checkmark", "Added to “\(name)”", nil)
        case .notAddedToPlaylist(let name, let error):
            (symbol, title, detail) = ("exclamationmark.triangle", "Couldn’t add to “\(name)”", error.message)
        case .playlistNotCreated(let name, let error):
            (symbol, title, detail) = ("exclamationmark.triangle", "Couldn’t create “\(name)”", error.message)
        case .playlistDeleted(let name): (symbol, title, detail) = ("trash", "Deleted “\(name)”", nil)
        case .playlistChangedElsewhere:
            (symbol, title, detail) = (
                "arrow.triangle.2.circlepath", "This playlist was changed elsewhere",
                "Your change wasn’t saved. This is the latest version."
            )
        case .nothingToPlay: (symbol, title, detail) = ("music.note", "Nothing to play here yet", nil)
        case .nothingSimilar: (symbol, title, detail) = ("music.note", "No similar songs found", nil)
        case .companionHidden:
            (symbol, title, detail) = ("eye.slash", "The mascot is hidden", "Bring her back in Settings › Mascot.")
        case .failed(let error): (symbol, title, detail) = ("exclamationmark.triangle", error.title, error.message)
        case .notSignedOut:
            (symbol, title, detail) = (
                "exclamationmark.triangle", "Couldn’t sign out", "The account couldn’t be removed from this device."
            )
        }
        self.init(id: notice.id, symbol: symbol, title: title, detail: detail) { account.dismiss(notice) }
    }

    private static func title(of songs: LeftOutSongs, minutes: Int) -> LocalizedStringResource {
        if songs.instrumental == 0 { return "Left out \(songs.long) songs of \(minutes) min or longer" }
        if songs.long == 0 { return "Left out \(songs.instrumental) instrumental versions" }
        return "Left out \(songs.long + songs.instrumental) long songs and instrumental versions"
    }
}
