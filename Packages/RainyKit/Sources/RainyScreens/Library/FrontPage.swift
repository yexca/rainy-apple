import Observation

/// The page that is on the screen, by what the pages of a window tell. A `Navigator` knows it as long as the system
/// tells it where the listener goes, which is not always so on a Mac.
@MainActor @Observable
public final class FrontPage {
    private struct Shown: Equatable {
        /// The same album can be open twice.
        let id: AnyHashable
        let page: Destination?
    }

    private var shown: [Shown] = []

    public init() {}

    /// nil for a page that only a place has, such as the home page.
    public var page: Destination? { shown.last?.page }

    /// - Parameter isFirst: The page is the first one of a place. What was there before is gone, even if it says so
    ///   later.
    public func appeared(_ id: AnyHashable, _ page: Destination?, isFirst: Bool) {
        if let known = shown.firstIndex(where: { $0.id == id }) {
            shown.removeSubrange((known + 1)...)
        } else if isFirst {
            shown = [Shown(id: id, page: page)]
        } else {
            shown.append(Shown(id: id, page: page))
        }
    }

    public func disappeared(_ id: AnyHashable) { shown.removeAll { $0.id == id } }
}
