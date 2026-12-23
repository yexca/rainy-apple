import SwiftUI

/// A bare symbol with room for a finger around it.
struct IconButtonStyle: ButtonStyle {
    var size = 44.0
    /// For a button that switches something. It is not told apart by its color alone.
    var isOn: Bool?
    /// Less important than what it stands next to.
    var isQuiet = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .foregroundStyle(isQuiet || isOn == false ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .frame(minWidth: size, minHeight: size)
            .background {
                if isOn == true { Circle().fill(.primary.opacity(0.16)).padding(4) }
            }
            .contentShape(.rect)
            .opacity(!isEnabled ? 0.3 : configuration.isPressed ? 0.5 : 1)
            .accessibilityAddTraits(isOn == true ? .isSelected : [])
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    static var icon: Self { IconButtonStyle() }
    static func icon(size: Double, isQuiet: Bool = false) -> Self { IconButtonStyle(size: size, isQuiet: isQuiet) }
    static func icon(size: Double = 44, isOn: Bool) -> Self { IconButtonStyle(size: size, isOn: isOn) }
}
