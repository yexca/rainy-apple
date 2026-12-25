import RainyScreens
import SwiftUI

extension View {
    /// Tells a Mac's window that this page is in front. When the listener comes back to a place there, the system makes
    /// a new stack, which begins with the first page and no longer follows the path of the `Navigator` (macOS 26).
    /// - Parameters:
    ///   - page: nil for one that only a place has.
    ///   - isFirst: The page is the first one of a place.
    func notesFront(_ page: Destination?, isFirst: Bool = false) -> some View {
        #if os(macOS)
        modifier(NotesFront(page: page, isFirst: isFirst))
        #else
        self
        #endif
    }
}

#if os(macOS)
private struct NotesFront: ViewModifier {
    let page: Destination?
    let isFirst: Bool
    @Environment(FrontPage.self) private var front
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { front.appeared(id, page, isFirst: isFirst) }
            .onDisappear { front.disappeared(id) }
    }
}
#endif
