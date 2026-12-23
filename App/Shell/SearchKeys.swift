import SwiftUI

extension View {
    /// Command-F at an iPad. A view that covers the window needs its own. The Mac has the keys in its menu. There, an
    /// iPad has the system's own Find with these keys, and leaves out a second command with them.
    func opensSearchWithKeys() -> some View {
        #if os(iOS)
        background { SearchKeys() }
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct SearchKeys: View {
    @Environment(\.openPage) private var openPage

    var body: some View {
        Button("Search Library") { openPage.search() }
            .keyboardShortcut("f")
            .hidden()
    }
}
#endif
