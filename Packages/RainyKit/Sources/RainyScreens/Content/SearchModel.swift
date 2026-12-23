import Foundation
import Observation
import RainyAPI
import RainyModel

/// The search screen. It asks when the listener stops typing.
@MainActor @Observable
public final class SearchModel {
    public var text = ""
    /// What was found last. It stays while the next answer is on its way.
    public private(set) var result: SearchResult?
    public private(set) var error: APIError?
    /// What `result` was found for.
    private var foundTerm = ""

    /// What is searched for: nothing changes when only a space was typed.
    public var term: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ObservationIgnored private let pause: Duration

    public init() { pause = .milliseconds(250) }
    init(pause: Duration) { self.pause = pause }

    /// Searches for the text as it is now. The task is canceled when the text changes.
    public func search(_ request: (String) async throws(APIError) -> SearchResult) async {
        let term = term
        guard !term.isEmpty else {
            (result, foundTerm, error) = (nil, "", nil)
            return
        }
        guard (try? await Task.sleep(for: pause)) != nil else { return }
        do {
            let found = try await request(term)
            if !Task.isCancelled { (result, foundTerm, error) = (found, term, nil) }
        } catch {
            if !Task.isCancelled, error != .canceled { self.error = error }
        }
    }

    /// The playlists with the text in their name, which the server does not search for. They change together with
    /// `result` and not with every letter.
    public func playlists(in all: [Playlist]) -> [Playlist] {
        result == nil ? [] : all.filter { $0.name.isMatch(for: foundTerm) }
    }

    /// Whether there is anything to show, which also makes a search worth keeping.
    public func hasFound(in playlists: [Playlist]) -> Bool {
        guard let result else { return false }
        return !(result.artists.isEmpty && result.albums.isEmpty && result.tracks.isEmpty)
            || !self.playlists(in: playlists).isEmpty
    }
}
