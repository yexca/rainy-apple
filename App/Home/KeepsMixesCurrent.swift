import RainyScreens
import SwiftUI

extension View {
    /// Loads the mixes for a page that shows them, and the next ones when their day or week begins.
    func keepsMixesCurrent(in model: HomeModel) -> some View { modifier(KeepsMixesCurrent(model: model)) }
}

private struct KeepsMixesCurrent: ViewModifier {
    let model: HomeModel
    @Environment(Account.self) private var account
    @Environment(\.scenePhase) private var phase

    private struct Trigger: Hashable {
        var account: Account.Version
        /// The app may sleep behind the screen, so it looks at the clock again when it comes back.
        var isVisible: Bool
    }

    private var trigger: Trigger { Trigger(account: account.version, isVisible: phase != .background) }

    func body(content: Content) -> some View {
        content.task(id: trigger) {
            guard trigger.isVisible else { return }
            while !Task.isCancelled {
                let next = await model.loadMixes(at: .now, in: .current, from: account)
                // Never without a pause, whatever happens to the clock.
                try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)))
            }
        }
    }
}
