import AVKit
import SwiftUI

/// The system's button for AirPlay. It looks for devices only while it is on the screen.
struct RouteButton {
    static func make() -> AVRoutePickerView {
        let button = AVRoutePickerView()
        #if os(iOS)
        button.tintColor = .label
        button.activeTintColor = .tintColor
        button.prioritizesVideoDevices = false
        #else
        button.isRoutePickerButtonBordered = false
        #endif
        return button
    }
}

#if os(iOS)
extension RouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView { Self.make() }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
#else
extension RouteButton: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView { Self.make() }
    func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}
#endif
