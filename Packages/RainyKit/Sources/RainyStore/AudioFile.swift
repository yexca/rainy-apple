import Foundation

/// Finds out what a file of music is.
public enum AudioFile {
    /// The extension the system needs to play a file, by its content: it does not play one with the wrong name. Nil for
    /// anything that is no music this app knows.
    public static func suffix(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        func bytes(from offset: UInt64, _ count: Int) -> [UInt8] {
            guard (try? handle.seek(toOffset: offset)) != nil else { return [] }
            return (try? handle.read(upToCount: count)).map(Array.init) ?? []
        }
        var head = bytes(from: 0, 64)
        guard head.starts(with: "ID3".utf8), head.count > 10 else { return suffix(ofHead: head) }
        // Tags come first, and a picture makes them long. Their length has 7 bits in each byte.
        let length = head[6..<10].reduce(UInt64(0)) { $0 << 7 | UInt64($1 & 0x7F) }
        head = bytes(from: 10 + length, 4096)
        // Some leave more room than they say.
        head.removeFirst(head.firstIndex { $0 != 0 } ?? 0)
        return suffix(ofHead: head) ?? "mp3"
    }

    private static func suffix(ofHead head: [UInt8]) -> String? {
        func has(_ text: String, at offset: Int = 0) -> Bool { head.dropFirst(offset).starts(with: text.utf8) }
        if has("fLaC") { return "flac" }
        if has("RIFF") || has("RF64"), has("WAVE", at: 8) { return "wav" }
        if has("FORM"), has("AIFF", at: 8) || has("AIFC", at: 8) { return "aiff" }
        if has("ftyp", at: 4) { return "m4a" }
        if has("OggS"), head.count > 26 {
            // The first page has one packet, which names the format. Before it comes a table with its length.
            let packet = 27 + Int(head[26])
            if has("OpusHead", at: packet) { return "opus" }
            if has("\u{1}vorbis", at: packet) { return "ogg" }
            return nil
        }
        guard head.count > 1, head[0] == 0xFF else { return nil }
        // Raw AAC has the same mark as MP3, and layer 0, which MP3 does not have.
        return switch head[1] & 0xF6 {
        case 0xF0: "aac"
        case 0xE2, 0xF2, 0xF4: "mp3"
        default: nil
        }
    }
}
