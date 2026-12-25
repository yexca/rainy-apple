import RainyScreens
import SwiftUI

/// The colors of the cover behind Now Playing. They drift slowly while music plays, and stop where they are when it
/// does not.
struct FlowingBackdrop: View {
    let palette: CoverPalette
    @Environment(Account.self) private var account
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        ZStack {
            Color(palette.base)
            // Who asks for more contrast or for less transparency gets one even color.
            if contrast == .standard, !reducesTransparency {
                FlowingFields(
                    colors: palette.fields,
                    isFlowing: account.player.isPlaying && !reducesMotion && !savesPower,
                    isInBackground: phase == .background
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }
}

/// Core Animation moves the fields: the system draws them without waking up the app for each picture.
private struct FlowingFields {
    let colors: [CoverColor]
    let isFlowing: Bool
    let isInBackground: Bool

    fileprivate func update(_ view: FlowingFieldsView, _ transaction: Transaction) {
        view.show(colors.map { Color($0) }, glides: transaction.animation != nil)
        (view.flow.isWanted, view.flow.isInBackground) = (isFlowing, isInBackground)
    }
}

#if os(iOS)
extension FlowingFields: UIViewRepresentable {
    func makeUIView(context: Context) -> FlowingFieldsView { FlowingFieldsView() }
    func updateUIView(_ view: FlowingFieldsView, context: Context) { update(view, context.transaction) }
}
#else
extension FlowingFields: NSViewRepresentable {
    func makeNSView(context: Context) -> FlowingFieldsView { FlowingFieldsView() }
    func updateNSView(_ view: FlowingFieldsView, context: Context) { update(view, context.transaction) }
}
#endif
