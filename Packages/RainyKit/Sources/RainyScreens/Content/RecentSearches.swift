import Foundation
import Observation

/// What the listener searched for last, newest first. It stays on this device, in the account's directory.
@MainActor @Observable
public final class RecentSearches {
    public private(set) var texts: [String]

    @ObservationIgnored private var file: URL?
    static let limit = 12

    init(in directory: URL) {
        let file = directory.appending(path: "searches.json")
        self.file = file
        texts = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
    }

    public func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != texts.first else { return }
        texts.removeAll { $0.compare(text, options: .caseInsensitive) == .orderedSame }
        texts.insert(text, at: 0)
        texts = Array(texts.prefix(Self.limit))
        save()
    }

    public func remove(_ text: String) {
        texts.removeAll { $0 == text }
        save()
    }

    public func clear() {
        texts = []
        save()
    }

    /// The account left this device. A search screen that closes after that must not bring its directory back.
    func end() {
        texts = []
        file = nil
    }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(texts).write(to: file, options: .atomic)
    }
}
