import RainyScreens
import SwiftUI

extension View {
    /// Loads what belongs to this moment, and the next of it when its day or week is over.
    /// - Parameters:
    ///   - version: Loads again when this changes.
    ///   - load: Tells when to load again.
    func keepsCurrent<Version: Hashable>(
        for version: Version, load: @escaping @MainActor (_ now: Date, _ timeZone: TimeZone) async -> Date
    ) -> some View {
        modifier(KeepsCurrent(version: version, load: load))
    }
}

private struct KeepsCurrent<Version: Hashable>: ViewModifier {
    let version: Version
    let load: @MainActor (Date, TimeZone) async -> Date
    @Environment(\.scenePhase) private var phase

    private struct Trigger: Hashable {
        var version: Version
        /// The app may sleep behind the screen, so it looks at the clock again when it comes back.
        var isVisible: Bool
    }

    private var trigger: Trigger { Trigger(version: version, isVisible: phase != .background) }

    func body(content: Content) -> some View {
        content.task(id: trigger) {
            guard trigger.isVisible else { return }
            while !Task.isCancelled {
                let next = await load(.now, .current)
                // Never without a pause, whatever happens to the clock.
                try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)))
            }
        }
    }
}
