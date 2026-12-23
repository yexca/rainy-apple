#if os(macOS)
import AppKit
import SwiftUI

/// Makes the window wider when it has to be. A minimum in SwiftUI only stops people from making it smaller.
struct WindowWidth: NSViewRepresentable {
    let minimum: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let minimum = minimum
        // Not now: the window is laying out this view.
        Task { widen(view.window, to: minimum) }
    }

    private func widen(_ window: NSWindow?, to minimum: CGFloat) {
        guard let window, window.frame.width < minimum, !window.styleMask.contains(.fullScreen) else { return }
        var frame = window.frame
        frame.size.width = minimum
        if let screen = window.screen?.visibleFrame {
            frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - minimum))
        }
        let reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.setFrame(frame, display: true, animate: !reducesMotion)
    }
}
#endif
