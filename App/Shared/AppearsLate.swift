import SwiftUI

extension View {
    /// Keeps a placeholder invisible for a moment, so that a quick answer does not make the screen flash.
    func appearsLate() -> some View { modifier(AppearsLate()) }
}

private struct AppearsLate: ViewModifier {
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                withAnimation { isVisible = true }
            }
    }
}
