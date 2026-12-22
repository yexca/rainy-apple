import Foundation

/// Recognizes the instrumental, off-vocal or karaoke version of a song by its title. Instrumental music itself is not
/// meant: only a version marker counts. The patterns are the web player's (`lib/instrumentals.ts`).
enum InstrumentalTitle {
    static func matches(_ title: String) -> Bool {
        // Folds full-width brackets, tildes and letters: （ｉｎｓｔ．） becomes (inst.).
        var rest = title.precomposedStringWithCompatibilityMapping.lowercased()
        guard hint.matches(rest) else { return false }

        var notes: [String] = []
        // Innermost brackets first, then the ones around them: `(Inst. [TV Size])`.
        while let taken = brackets.take(from: &rest) { notes += taken }
        notes += wrapped.take(from: &rest) ?? []
        notes += separated.take(from: &rest) ?? []

        guard letterOrDigit.matches(rest) else { return false }
        if notes.contains(where: { !credit.matches($0) && (marker.matches($0) || mr.matches($0)) }) { return true }
        guard let start = tail.firstMatch(in: rest) else { return false }
        return letterOrDigit.matches(String(rest[..<start]))
    }

    /// Every pattern below needs one of these. Most titles have none, which spares them the rest.
    private static let hint = Pattern("inst|vocal|karaoke|backing|minus|mr|伴奏|人[声聲]|卡拉|カラオケ|オフ|インスト|반주")

    /// Bracketed annotations: `(…)`, `[…]`, `{…}`, `【…】`, `〔…〕`, `〈…〉`.
    private static let brackets = Pattern(#"[(\[{【〔〈]([^()\[\]{}【】〔〕〈〉]*)[)\]}】〕〉]"#)
    /// Annotations between dashes or tildes: `-Instrumental-`, `~off vocal~`.
    private static let wrapped = Pattern(#"(?:^|\s)[\-~〜–—]\s*([^\-~〜–—]+?)\s*[\-~〜–—](?=\s|$)"#)
    /// What follows a spaced separator: `Song - Instrumental`, `Song / off vocal`.
    private static let separated = Pattern(#"\s[\-~〜–—/]\s(.+)$"#)

    /// What may follow a Latin marker: version words, then the annotation's end or a list separator, as in
    /// `(Instrumental Ver. 2)` and `(Karaoke, Remastered)`. Any other word makes the marker part of a name.
    private static let afterLatin =
        #"(?:\s*(?:ver(?:sion|\.)?|mix|remix|edit|tv|size|short|full|remaster(?:ed)?|[0-9]+)"#
        + #"(?!\p{L}))*\s*(?:$|[,;/&+:・\-])"#

    /// Version markers inside an annotation.
    private static let marker = Pattern([
        #"(?<![a-z0-9_])(?:instrumentals?|inst\.?|off[\s\-]?vocals?|vocals?[\s\-]?off|karaoke|backing[\s\-]?tracks?"#
            + #"|minus[\s\-]?one|(?:no|without)[\s\-]vocals?)(?![\p{L}\p{N}])(?="# + afterLatin + ")",
        "(?<![无無])(?:纯|純)?伴奏",
        "[无無]人[声聲]",
        #"卡拉\s?ok"#,
        #"カラオケ|オフ[・\s]?ボーカル|インスト"#,
        "반주",
    ].joined(separator: "|"))

    /// `MR` (Korean releases) only as the whole annotation: `(MR)`, `[MR ver.]`.
    private static let mr = Pattern(#"^mr(?:\s*ver(?:sion|\.)?)?$"#)

    /// An annotation that credits someone, such as `(feat. Karaoke Kid)`, is no version marker.
    private static let credit = Pattern(
        #"^(?:feat\.?|ft\.?|featuring|with|prod\.?|produced by|cv[.:]?|vo[.:]?)(?!\p{L})"#
    )

    private static let japaneseVersion = #"\s*(?:版|ver(?:sion|\.)?|バージョン)"#

    /// A marker that ends the title without brackets: `歌名伴奏`, `Song Off Vocal Ver.`. Words that also end ordinary
    /// titles, such as `ひとりカラオケ`, need a version word.
    private static let tail = Pattern("(?:" + [
        #"(?<![无無])(?:纯|純)?伴奏(?:版|ver\.?)?"#,
        "[无無]人[声聲]版?",
        #"オフ[・\s]?ボーカル(?:"# + japaneseVersion + ")?",
        "(?:カラオケ|インスト(?:ゥルメンタル)?)" + japaneseVersion,
        #"\s(?:off[\s\-]?vocals?|(?:instrumental|inst\.?|karaoke)\s*ver(?:sion|\.)?)"#,
    ].joined(separator: "|") + #")\s*$"#)

    private static let letterOrDigit = Pattern(#"[\p{L}\p{N}]"#)
}

/// `NSRegularExpression` instead of `Regex`: these run for every song of a list, and it is many times faster.
private struct Pattern {
    private let expression: NSRegularExpression

    init(_ pattern: String) {
        do { expression = try NSRegularExpression(pattern: pattern) } catch { fatalError("\(pattern): \(error)") }
    }

    func matches(_ text: String) -> Bool { firstMatch(in: text) != nil }

    /// Where the first match starts.
    func firstMatch(in text: String) -> String.Index? {
        let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        return match.flatMap { Range($0.range, in: text)?.lowerBound }
    }

    /// Removes every match and returns what its group holds; nil when there is none.
    func take(from text: inout String) -> [String]? {
        let matches = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return nil }
        let notes = matches.compactMap { Range($0.range(at: 1), in: text).map { trimmed(text[$0]) } }
        text = expression.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " "
        )
        return notes
    }

    private func trimmed(_ text: Substring) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
