import Foundation
import Observation
import RainyAPI
import RainyModel

/// What the listener chose to narrow down a list. `Navigator` keeps it while the page is open.
@MainActor @Observable
public final class ListFilterModel {
    /// As it is typed.
    public var text = ""
    public var genre: String?
    public var isStarred = false
    /// What there is to choose from, for a list of albums or songs.
    public let genres = Loader<[Genre]>()

    /// What the list is asked for: the text follows when the listener stops typing.
    public var filter: ListFilter { ListFilter(text: term, genre: genre, isStarred: isStarred) }

    private var term = ""
    @ObservationIgnored private let pause: Duration

    public init() { pause = .milliseconds(250) }
    init(pause: Duration) { self.pause = pause }

    /// Takes over the text as it is now. The task is canceled when the text changes.
    public func applyText() async {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != term else { return }
        // Nobody types on after the field was cleared.
        if !typed.isEmpty, (try? await Task.sleep(for: pause)) == nil { return }
        if !Task.isCancelled { term = typed }
    }

    public func loadGenres(from account: Account) async {
        await genres.update(to: account.version) { () async throws(APIError) in try await account.send(.genres) }
    }

    public func clear() { (text, term, genre, isStarred) = ("", "", nil, false) }
}
