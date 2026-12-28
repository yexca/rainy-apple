import Foundation
import RainyModel
import RainyPlayer

extension Track {
    /// The same in every language, as in FLAC. Empty when the server does not know it.
    var formatName: String {
        // The server says "mp4/aac" or "flac". PCM tells nothing about a file, and its suffix does.
        let codec = codec.split(separator: "/").last.map(String.init) ?? ""
        let code = (codec.isEmpty || codec.hasPrefix("pcm") ? suffix : codec).lowercased()
        // The longer ones are words, as in Vorbis.
        return StreamFormat(rawValue: code)?.name ?? (code.count > 4 ? code.capitalized : code.uppercased())
    }

    /// Everything that is known about the file, as in "FLAC · 24-bit · 96 kHz · 2,304 kbps".
    var soundText: String {
        var parts = [formatName]
        // Files with loss have a nominal one that means nothing.
        if isLossless, bitDepth > 0 { parts.append(String(localized: "\(bitDepth)-bit")) }
        if sampleRate > 0 {
            let rate = Measurement(value: Double(sampleRate) / 1000, unit: UnitFrequency.kilohertz)
            parts.append(rate.formatted(.measurement(width: .abbreviated, usage: .asProvided)))
        }
        if bitrate > 0 { parts.append(String(localized: "\(bitrate) kbps")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension Transcode {
    var soundText: String { [format.name, String(localized: "\(bitrate) kbps")].joined(separator: " · ") }
}
