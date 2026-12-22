/// Reads a `text/event-stream` byte by byte. `AsyncBytes.lines` would drop the empty lines that end an event.
struct EventParser {
    struct Message: Equatable {
        var name = ""
        var data = ""
    }

    private var line: [UInt8] = []
    private var name = ""
    private var data: [String] = []
    private var followsCarriageReturn = false

    /// Returns the message that this byte completes.
    mutating func read(_ byte: UInt8) -> Message? {
        let isSecondOfPair = followsCarriageReturn && byte == UInt8(ascii: "\n")
        followsCarriageReturn = byte == UInt8(ascii: "\r")
        if isSecondOfPair { return nil }
        guard byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") else {
            line.append(byte)
            return nil
        }
        defer { line.removeAll(keepingCapacity: true) }
        if line.isEmpty { return endMessage() }
        readField()
        return nil
    }

    private mutating func readField() {
        let parts = line.split(separator: UInt8(ascii: ":"), maxSplits: 1, omittingEmptySubsequences: false)
        var value = parts.count == 2 ? parts[1] : []
        if value.first == UInt8(ascii: " ") { value = value.dropFirst() }
        switch String(decoding: parts[0], as: UTF8.self) {
        case "event": name = String(decoding: value, as: UTF8.self)
        case "data": data.append(String(decoding: value, as: UTF8.self))
        default: break // A comment, which has no name, or a field the app has no use for.
        }
    }

    private mutating func endMessage() -> Message? {
        defer { (name, data) = ("", []) }
        return data.isEmpty ? nil : Message(name: name, data: data.joined(separator: "\n"))
    }
}
