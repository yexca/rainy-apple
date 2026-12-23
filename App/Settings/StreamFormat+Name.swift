import RainyModel

extension StreamFormat {
    /// A name of its own in every language.
    var name: String {
        switch self {
        case .mp3: "MP3"
        case .aac: "AAC"
        case .opus: "Opus"
        }
    }
}
