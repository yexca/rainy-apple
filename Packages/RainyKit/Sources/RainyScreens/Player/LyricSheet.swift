import Foundation
import RainyModel

/// The lyrics of a queue entry as the screen shows them: a line and its translations are one line.
public struct LyricSheet: Equatable, Sendable {
    public struct Line: Identifiable, Equatable, Sendable {
        /// Its place in the sheet.
        public let id: Int
        /// Seconds from the start of the entry; nil in lyrics without times.
        public let start: TimeInterval?
        /// "" for a pause.
        public internal(set) var text: String
        public internal(set) var translations: [String] = []

        /// The language to draw the text in, because Chinese characters look different in each: `ja`, `ko`, or `zh`.
        public static func language(of text: String) -> String? {
            let count = LetterCount(text)
            if count.kana > 0 { return "ja" }
            if count.hangul > 0 { return "ko" }
            return count.han > count.other ? "zh" : nil
        }
    }

    public let isSynced: Bool
    public let lines: [Line]

    public static let none = LyricSheet(isSynced: false, lines: [])

    public var isEmpty: Bool { lines.isEmpty }
    public var hasTranslations: Bool { lines.contains { !$0.translations.isEmpty } }

    /// - Parameter segment: Takes only what is sung in this part of the file. Lyrics without times belong to the
    ///   whole file, so a segment has none.
    public init(_ lyrics: Lyrics, segment: TrackSegment? = nil) {
        guard let segment else {
            let lines = lyrics.lines.map { ($0.start, $0.text) }
            self.init(isSynced: lyrics.synced, lines: Self.grouped(lines, isSynced: lyrics.synced))
            return
        }
        // A line that starts a little before the segment still belongs to its song.
        let times = (segment.startMs - 2000)..<max(segment.endMs, segment.startMs)
        let sung = lyrics.lines.filter { lyrics.synced && times.contains($0.start) }
        let lines = sung.map { (max(0, $0.start - segment.startMs), $0.text) }
        self.init(isSynced: lyrics.synced, lines: Self.grouped(lines, isSynced: true))
    }

    private init(isSynced: Bool, lines: [Line]) {
        self.isSynced = isSynced
        self.lines = lines
    }

    /// The line that is sung; nil before the first one.
    public func activeLine(at position: TimeInterval) -> Line? {
        guard isSynced else { return nil }
        // The clock and the lyrics are rounded differently, and a jump to a line should land on it.
        return lines.last { ($0.start ?? 0) <= position + 0.01 }
    }

    /// When the next line begins, for a screen that draws only then.
    public func nextStart(after position: TimeInterval) -> TimeInterval? {
        guard isSynced else { return nil }
        return lines.lazy.compactMap(\.start).first { $0 > position + 0.01 }
    }

    private static func grouped(_ source: [(start: Int64, text: String)], isSynced: Bool) -> [Line] {
        var lines: [Line] = []
        var last: Int64?
        for (start, text) in source {
            let text = text.trimmingCharacters(in: .whitespaces)
            // Lines with the same time are one line in several languages.
            if isSynced, start == last, let previous = lines.last, !previous.text.isEmpty {
                if !text.isEmpty, text != previous.text, !previous.translations.contains(text) {
                    lines[lines.count - 1].translations.append(text)
                }
                continue
            }
            lines.append(Line(id: lines.count, start: isSynced ? Double(start) / 1000 : nil, text: text))
            last = start
        }
        split(&lines)
        return lines
    }

    /// Splits lines that hold both languages, if this is how most of them are written.
    private static func split(_ lines: inout [Line]) {
        let candidates = lines.filter { $0.translations.isEmpty && BilingualLine.couldBeOriginal($0.text) }
        let found = candidates.compactMap { line in BilingualLine(line.text).map { (line.id, $0) } }
        guard found.count >= 2, Double(found.count) >= 0.6 * Double(candidates.count) else { return }
        for (id, line) in found {
            lines[id].text = line.original
            lines[id].translations = [line.translation]
        }
    }
}
