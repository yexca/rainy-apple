import AVFoundation
import Synchronization

/// A sine tone in a file format, made by the system's encoders.
enum Sound: String, CaseIterable {
    case wav, flac, alac, aac
    /// AAC frames without a container, which is what a live transcode looks like.
    case adts

    var type: String {
        switch self {
        case .wav: "audio/wav"
        case .flac: "audio/flac"
        case .alac, .aac: "audio/mp4"
        case .adts: "audio/aac"
        }
    }

    /// Every sound is encoded once, and not on the main actor.
    func data(seconds: Int) async throws -> Data {
        let making = Self.made.withLock { made in
            let making = made["\(rawValue)-\(seconds)"] ?? Task { try encode(seconds: seconds) }
            made["\(rawValue)-\(seconds)"] = making
            return making
        }
        return try await making.value
    }

    private static let made = Mutex<[String: Task<Data, any Error>]>([:])

    private func encode(seconds: Int) throws -> Data {
        var settings: [String: Any] = [AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        let suffix: String
        switch self {
        case .wav:
            suffix = "wav"
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
        case .flac:
            suffix = "flac"
            settings[AVFormatIDKey] = kAudioFormatFLAC
        case .alac:
            suffix = "m4a"
            settings[AVFormatIDKey] = kAudioFormatAppleLossless
        case .aac, .adts:
            suffix = self == .aac ? "m4a" : "aac"
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
            settings[AVEncoderBitRateKey] = 64_000
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(suffix)")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(seconds * 44_100)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0]
        else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) { samples[frame] = 0.3 * sin(Float(frame % 44_100) * 2 * .pi * 440 / 44_100) }
        try file.write(from: buffer)
        file.close()
        return try Data(contentsOf: url)
    }
}

extension Data {
    /// ADTS data without its first `seconds`: a transcode that starts inside the file.
    func droppingADTS(seconds: Double) -> Data {
        var frames = Int((seconds * 44_100 / 1024).rounded())
        var at = startIndex
        while frames > 0, at + 6 < endIndex {
            at += Int(self[at + 3] & 3) << 11 | Int(self[at + 4]) << 3 | Int(self[at + 5]) >> 5
            frames -= 1
        }
        return at < endIndex ? Data(self[at...]) : Data()
    }
}
