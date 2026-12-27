/// What is lost for good when an account goes from this device.
public struct AccountLoss: Equatable, Sendable {
    public let hasDownloads: Bool
    /// Whether some of them could not be downloaded again.
    public var hasOnlyCopies = false
    /// Plays, stars, and positions that the server was not told yet.
    public let unsentCount: Int

    var isNothing: Bool { !hasDownloads && unsentCount == 0 }
}

extension Account {
    /// Changes that the server still takes while the account signs out are not lost.
    public var loss: AccountLoss {
        AccountLoss(
            hasDownloads: hasSomeDownloads, hasOnlyCopies: lossWithDownloads != .nothing,
            unsentCount: session.unsentCount
        )
    }
}
