import RainyScreens
import SwiftUI

/// Changes the kind of picked songs: side by side where the names fit, else a menu.
struct PickKindPicker: View {
    @Bindable var model: HomeModel
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
        } else {
            ViewThatFits(in: .horizontal) {
                picker.pickerStyle(.segmented).fixedSize()
                picker.pickerStyle(.menu)
            }
        }
    }

    private var picker: some View {
        Picker("Picked for You", selection: $model.pickKind) {
            ForEach(model.pickKinds, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
        .labelsHidden()
    }
}
