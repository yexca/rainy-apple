import RainyScreens
import SwiftUI

/// Why a playlist cannot be saved like this.
struct PlaylistFormProblem: View {
    let problem: PlaylistForm.Problem

    var body: some View {
        Label {
            switch problem {
            case .missing: Text("Please enter a name.")
            case .tooLong(let limit): Text("Use at most \(limit) characters.")
            }
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .foregroundStyle(.red)
    }
}
