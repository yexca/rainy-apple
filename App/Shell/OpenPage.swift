import RainyScreens
import SwiftUI

/// Opens a page of the library, also from the player that covers it.
struct OpenPage: Equatable {
    private let navigator: Navigator?
    private let presentation: PlayerPresentation?

    init(_ navigator: Navigator? = nil, _ presentation: PlayerPresentation? = nil) {
        self.navigator = navigator
        self.presentation = presentation
    }

    func callAsFunction(_ page: Destination) {
        presentation?.isExpanded = false
        navigator?.open(page)
    }

    /// Opens the search, ready to type.
    func search() {
        presentation?.isExpanded = false
        navigator?.search()
    }

    static func == (one: Self, other: Self) -> Bool {
        one.navigator === other.navigator && one.presentation === other.presentation
    }
}

extension EnvironmentValues {
    @Entry var openPage = OpenPage()
}

extension FocusedValues {
    /// For the menu bar: opens a page in the window in front.
    @Entry var openPage: OpenPage?
}
