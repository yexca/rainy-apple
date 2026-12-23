/// What a letter belongs to, as far as telling an original from its Chinese translation needs it.
enum Script {
    case han, kana, hangul
    /// Latin, Cyrillic, Greek, and every other alphabet.
    case other

    /// nil for what is not a letter. Kana includes the long vowel mark.
    init?(_ scalar: Unicode.Scalar) {
        switch scalar.value {
        case 0x3041...0x3096, 0x309D...0x309F, 0x30A1...0x30FA, 0x30FC...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D:
            self = .kana
        case 0x2E80...0x2FD5, 0x3005, 0x3007, 0x3021...0x3029, 0x3038...0x303B, 0x3400...0x4DBF, 0x4E00...0x9FFF,
             0xF900...0xFAFF, 0x20000...0x3FFFF:
            self = .han
        case 0x1100...0x11FF, 0x3131...0x318E, 0xA960...0xA97F, 0xAC00...0xD7FF, 0xFFA0...0xFFDC:
            self = .hangul
        default:
            guard scalar.properties.isAlphabetic, scalar.properties.generalCategory.isLetter else { return nil }
            self = .other
        }
    }
}

private extension Unicode.GeneralCategory {
    var isLetter: Bool {
        switch self {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }
}

/// The letters of a text by script.
struct LetterCount {
    private(set) var han = 0
    private(set) var kana = 0
    private(set) var hangul = 0
    private(set) var other = 0

    init(_ text: some StringProtocol) {
        for scalar in text.unicodeScalars {
            switch Script(scalar) {
            case .han: han += 1
            case .kana: kana += 1
            case .hangul: hangul += 1
            case .other: other += 1
            case nil: break
            }
        }
    }
}
