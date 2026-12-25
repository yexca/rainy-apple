import RainyPlayer

/// Tells everybody who waits for the server that it answered somebody.
@MainActor
final class Connection {
    weak var player: PlayerStore?
    let outbox: Outbox
    let downloads: Downloads

    init(outbox: Outbox, downloads: Downloads) {
        self.outbox = outbox
        self.downloads = downloads
    }

    /// Whether the player waits for the server.
    var isAway: Bool { player?.isOffline == true }

    /// - Parameter player: Whether the player has to hear it, too. It asks for itself before it believes that.
    func serverAnswered(tells player: Bool = true) {
        outbox.wake()
        downloads.serverAnswered()
        if player, isAway { self.player?.checkConnection() }
    }
}
