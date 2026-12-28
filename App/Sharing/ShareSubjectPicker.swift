import RainyScreens
import SwiftUI

/// Whether the picture shows the cover or lyrics.
struct ShareSubjectPicker: View {
    @Bindable var model: ShareModel

    var body: some View {
        Picker("Picture", selection: $model.subject) {
            Text("Cover").tag(ShareModel.Subject.cover)
            Text("Lyrics").tag(ShareModel.Subject.lyrics)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
