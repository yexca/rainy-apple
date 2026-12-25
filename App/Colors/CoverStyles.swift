import RainyScreens
import SwiftUI

extension Color {
    nonisolated init(_ color: CoverColor) { self.init(.sRGB, red: color.red, green: color.green, blue: color.blue) }
}

/// The accent color of a window. Glass over something bright is light, also in the dark appearance.
nonisolated struct CoverAccent: ShapeStyle, Hashable {
    private let light: CoverColor
    private let dark: CoverColor

    /// nil when the app looks as usual.
    @MainActor
    init?(_ colors: WindowColors) {
        guard let light = colors.palette(isDark: false), let dark = colors.palette(isDark: true) else { return nil }
        (self.light, self.dark) = (light.accent, dark.accent)
    }

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Color(environment.colorScheme == .dark ? dark : light).resolve(in: environment)
    }
}

nonisolated extension EnvironmentValues {
    /// The colors that a cover gives to what is around here. nil where the app looks as usual.
    @Entry var coverPalette: CoverPalette?
    /// Behind white text, also in sheets, which take nothing else of the colors but the accent. nil for the usual one.
    @Entry var coverFill: Color?
    /// How much of the top of the window the system needs for itself, in points.
    @Entry var windowTop = 0.0
}

extension View {
    /// For what stands on glass. The system changes its own colors there, by what lies below.
    func onGlass() -> some View { environment(\.coverPalette, nil) }

    /// For the symbols on the glass of a bar. The system makes them light or dark by what lies below, but not a color
    /// of ours.
    func inBar() -> some View { tint(nil) }

    /// For what a menu in a form has chosen.
    func quietValue() -> some View { modifier(QuietChoice()) }

    /// For a button that is filled and has white text. The accent color of the dark appearance is too light for that.
    func filledByCover(otherwise usual: Color?) -> some View { modifier(FilledByCover(usual: usual)) }

    /// For the button of a toolbar that ends what one does.
    func confirmsInCover() -> some View { modifier(ConfirmsInCover()) }
}

private struct QuietChoice: ViewModifier {
    @Environment(\.coverPalette) private var palette

    func body(content: Content) -> some View {
        // The menu keeps the color it was made with, so there is a new one for each. The row stays the same.
        ZStack { content.tint(palette.map { Color($0.secondary) }).id(palette?.secondary) }
    }
}

private struct FilledByCover: ViewModifier {
    let usual: Color?
    @Environment(\.coverFill) private var fill

    func body(content: Content) -> some View { content.tint(fill ?? usual) }
}

private struct ConfirmsInCover: ViewModifier {
    @Environment(\.coverFill) private var fill
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if os(iOS)
        // The place alone gives it this style, but always in the accent color of the app.
        let button = content.buttonStyle(.glassProminent)
        // The system decides on the text: white in the light appearance, black in the dark one, where the accent color
        // is light.
        if scheme == .dark { button } else { button.tint(fill) }
        #else
        content.tint(fill)
        #endif
    }
}

/// Text that is less important. The system's own gray is too faint on the colors of a cover.
struct QuietStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.coverPalette.map { AnyShapeStyle(Color($0.secondary)) } ?? AnyShapeStyle(.secondary)
    }
}

/// The title and the footer of a section, and the explanation of a switch, which the system makes gray by itself.
struct SectionTitleStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.coverPalette.map { AnyShapeStyle(Color($0.secondary)) } ?? AnyShapeStyle(.foreground)
    }
}

extension ShapeStyle where Self == QuietStyle {
    static var quiet: Self { Self() }
}

extension ShapeStyle where Self == SectionTitleStyle {
    static var sectionTitle: Self { Self() }
}
