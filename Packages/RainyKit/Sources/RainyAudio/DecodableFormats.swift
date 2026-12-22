import RainyModel

extension Track {
    /// Whether AVFoundation decodes the file. The system cannot be asked: on iOS it claims Vorbis without playing it.
    var isDecodable: Bool {
        // "mp4/alac" is a container and what it holds; "flac" is both.
        let content = codec.split(separator: "/").last ?? ""
        switch suffix {
        case "mp3", "aac", "flac", "wav", "aif", "aiff", "opus":
            return true
        case "m4a", "m4b", "mp4", "alac":
            return ["aac", "alac", ""].contains(content)
        case "ogg", "oga":
            #if os(macOS)
            return ["opus", "vorbis"].contains(content)
            #else
            return content == "opus"
            #endif
        default:
            return false
        }
    }
}
