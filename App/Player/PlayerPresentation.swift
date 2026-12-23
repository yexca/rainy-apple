import Observation

/// What of the player a window shows.
@Observable
final class PlayerPresentation {
    /// Now Playing covers the window.
    var isExpanded = false
    /// What stands next to the cover, or in its place where the window is narrow.
    var panel: PlayerPanel?
    /// The queue or the lyrics next to the library, on the Mac.
    var showsInspector = false
    var inspected = PlayerPanel.queue

    func toggle(_ panel: PlayerPanel) { self.panel = self.panel == panel ? nil : panel }

    func toggleInspector(_ panel: PlayerPanel) {
        if showsInspector, inspected == panel {
            showsInspector = false
        } else {
            inspected = panel
            showsInspector = true
        }
    }
}
