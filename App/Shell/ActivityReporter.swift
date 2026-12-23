import SwiftUI

#if os(iOS)
/// Reports every touch in the window, also in sheets, and takes none away from anybody.
struct ActivityReporter: UIViewRepresentable {
    let report: () -> Void

    func makeUIView(context: Context) -> Watcher { Watcher(report: report) }
    func updateUIView(_ view: Watcher, context: Context) { view.touches.report = report }

    final class Watcher: UIView {
        let touches: TouchObserver

        init(report: @escaping () -> Void) {
            touches = TouchObserver(report: report)
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func willMove(toWindow window: UIWindow?) {
            super.willMove(toWindow: window)
            touches.view?.removeGestureRecognizer(touches)
            window?.addGestureRecognizer(touches)
        }
    }

    final class TouchObserver: UIGestureRecognizer {
        var report: () -> Void

        init(report: @escaping () -> Void) {
            self.report = report
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            report()
            // A gesture that failed is in nobody's way.
            state = .failed
        }
    }
}
#else
/// Reports what the pointer and the keyboard do in the app's windows.
struct ActivityReporter: NSViewRepresentable {
    let report: () -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.report = report }
    func makeCoordinator() -> Coordinator { Coordinator(report: report) }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.stop() }

    final class Coordinator {
        var report: () -> Void
        private var monitor: Any?

        init(report: @escaping () -> Void) {
            self.report = report
            let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel, .mouseMoved]
            monitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                self?.report()
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
#endif
