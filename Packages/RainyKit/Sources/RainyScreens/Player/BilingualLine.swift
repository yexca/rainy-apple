import Foundation

/// An original line and its Chinese translation that a lyrics file has in one line: `君の名前を 你的名字` or
/// `窓をあけておくよ「我会开着窗 等雨停下」`. These are the web app's rules.
struct BilingualLine: Equatable {
    let original: String
    let translation: String

    /// nil unless text that is not Chinese is followed by text that is nothing but Chinese.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let line = Self.bracketed(text) ?? Self.spaced(text) ?? Self.joined(text) else { return nil }
        self = line
    }

    private init(original: String, translation: String) {
        self.original = original
        self.translation = translation
    }

    /// Whether a line could be an original: its text is not Chinese, and it does not name who wrote the song.
    static func couldBeOriginal(_ line: String) -> Bool {
        let count = LetterCount(line)
        let isForeign = count.kana > 0 || count.hangul > 0 || (count.other > 0 && count.other >= count.han)
        return isForeign && !isCredit(line)
    }

    /// `词：某某`: a short Chinese label and a colon.
    private static func isCredit(_ line: String) -> Bool {
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return false }
        let label = line[..<colon].trimmingCharacters(in: .whitespaces)
        return (1...4).contains(label.count) && label.unicodeScalars.allSatisfy { Script($0) == .han }
    }

    // MARK: The three ways to write it

    private static let brackets: [Character: Character] = ["」": "「", "』": "『", "）": "（", ")": "(", "】": "【"]

    /// The translation ends the line in brackets.
    private static func bracketed(_ text: String) -> Self? {
        guard let close = text.last, let bracket = brackets[close],
              let open = text.lastIndex(of: bracket), open > text.startIndex
        else { return nil }
        let original = text[..<open].trimmingCharacters(in: .whitespaces)
        let translation = text[text.index(after: open)...].dropLast().trimmingCharacters(in: .whitespaces)
        guard isOriginal(original), isChinese(words(translation)) else { return nil }
        return Self(original: original, translation: translation)
    }

    /// The translation is everything after the last word that is not Chinese.
    private static func spaced(_ text: String) -> Self? {
        let words = words(text)
        var start = (words.lastIndex { Word($0) == .foreign } ?? -1) + 1
        // A sign such as `♪` before the translation belongs to the original.
        while start < words.count, Word(words[start]) == .neutral { start += 1 }
        guard start > 0, start < words.count else { return nil }
        let original = words[..<start].joined(separator: " ")
        let translation = words[start...]
        // A translation does not start with a Latin letter: `once「…」` is the end of the original.
        guard let first = translation.first?.unicodeScalars.first, Script(first) != .other,
              isOriginal(original), isChinese(Array(translation))
        else { return nil }
        return Self(original: original, translation: translation.joined(separator: " "))
    }

    /// Nothing is between the two. Only where the script changes for sure, so not after Japanese.
    private static func joined(_ text: String) -> Self? {
        let opening: Set<Unicode.Scalar> = ["「", "『", "（", "【", "《", "〈"]
        let scalars = text.unicodeScalars
        guard let start = scalars.firstIndex(where: { Script($0) == .han || opening.contains($0) }),
              start > text.startIndex
        else { return nil }
        let original = text[..<start].trimmingCharacters(in: .whitespaces)
        let translation = text[start...].trimmingCharacters(in: .whitespaces)
        let count = LetterCount(original)
        guard count.kana == 0, count.han == 0, isOriginal(original), isChinese(words(translation)) else { return nil }
        return Self(original: original, translation: translation)
    }

    // MARK: Words

    private enum Word {
        case chinese, neutral, foreign

        init(_ word: some StringProtocol) {
            let count = LetterCount(word)
            if count.kana > 0 || count.hangul > 0 {
                self = .foreign
            } else if count.han > count.other {
                // With a few Latin letters, as in `T恤`, it is still Chinese.
                self = .chinese
            } else {
                self = count.other > 0 ? .foreign : .neutral
            }
        }
    }

    private static func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }

    private static func isChinese(_ words: [Substring]) -> Bool {
        let kinds = words.map { Word($0) }
        return kinds.contains(.chinese) && !kinds.contains(.foreign)
    }

    /// Chinese with some English in it is not an original.
    private static func isOriginal(_ text: String) -> Bool {
        let count = LetterCount(text)
        return count.kana > 0 || count.hangul > 0 || (count.han == 0 && count.other > 0)
    }
}
