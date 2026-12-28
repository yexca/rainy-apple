import Observation
import RainyPlayer

/// What the listener chooses for a picture of a song or of some lines of its lyrics.
@MainActor @Observable
public final class ShareModel {
    public enum Subject: CaseIterable, Sendable { case cover, lyrics }

    /// More would be small, or most of the song.
    public static let maxLines = 6

    public let entry: QueueEntry
    public var subject: Subject {
        didSet { chooseFirstLine() }
    }
    public var showsTranslations = true
    public private(set) var chosen: Set<LyricSheet.Line.ID> = []
    private let lyrics = Loader<LyricSheet>()

    public init(_ song: SongToShare) {
        entry = song.entry
        subject = song.line == nil ? .cover : .lyrics
        if let line = song.line { chosen = [line] }
    }

    /// The lines there are to choose from. A pause is none.
    public var lines: [LyricSheet.Line] { lyrics.value?.lines.filter { !$0.text.isEmpty } ?? [] }
    public var hasTranslations: Bool { lyrics.value?.hasTranslations ?? false }

    /// nil until the lyrics are there.
    public var card: ShareCard? {
        guard subject == .lyrics else { return ShareCard(title: entry.title, artist: entry.artist, lines: []) }
        let lines = lines.filter { chosen.contains($0.id) }.map {
            ShareCard.Line(text: $0.text, translations: showsTranslations ? $0.translations : [])
        }
        return lines.isEmpty ? nil : ShareCard(title: entry.title, artist: entry.artist, lines: lines)
    }

    public func loadLyrics(from account: Account) async {
        await lyrics.load(entry, from: account)
        guard lyrics.value != nil || lyrics.error != nil else { return }
        // What was chosen can be a pause, or belong to lyrics that are different now.
        chosen.formIntersection(lines.map(\.id))
        if lines.isEmpty { subject = .cover } else { chooseFirstLine() }
    }

    public func canChoose(_ line: LyricSheet.Line) -> Bool { chosen.contains(line.id) || chosen.count < Self.maxLines }

    /// Adds a line or takes it away. The last one stays, because the picture would be empty.
    public func toggle(_ line: LyricSheet.Line) {
        if chosen.contains(line.id) {
            if chosen.count > 1 { chosen.remove(line.id) }
        } else if canChoose(line) {
            chosen.insert(line.id)
        }
    }

    private func chooseFirstLine() {
        if subject == .lyrics, chosen.isEmpty, let line = lines.first { chosen = [line.id] }
    }
}
