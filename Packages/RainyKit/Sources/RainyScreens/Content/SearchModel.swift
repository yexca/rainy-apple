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

    /// What is searched for: nothing changes when only a space was typed.
    public var term: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ObservationIgnored private let pause: Duration

    public init() { pause = .milliseconds(250) }
    init(pause: Duration) { self.pause = pause }

    /// Searches for the text as it is now. The task is canceled when the text changes.
    public func search(_ request: (String) async throws(APIError) -> SearchResult) async {
        let term = term
        guard !term.isEmpty else {
            (result, error) = (nil, nil)
            return
        }
        guard (try? await Task.sleep(for: pause)) != nil else { return }
        do {
            let found = try await request(term)
            if !Task.isCancelled { (result, error) = (found, nil) }
        } catch {
            if !Task.isCancelled, error != .canceled { self.error = error }
        }
    }
}

extension SearchResult {
    public var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty }
}
