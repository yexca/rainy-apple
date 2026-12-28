/// What is on a picture to share. It says nothing about the server or the listener.
public struct ShareCard: Hashable, Sendable {
    public struct Line: Hashable, Sendable {
        public let text: String
        public let translations: [String]
    }

    public let title: String
    public let artist: String
    /// Empty for the song itself, which shows its cover large.
    public let lines: [Line]
}
