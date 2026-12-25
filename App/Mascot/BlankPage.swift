import RainyScreens
import SwiftUI

/// A page with nothing to show, and why: the mascot where there is room for her, or else a symbol.
struct BlankPage<Description: View, Actions: View>: View {
    let title: LocalizedStringResource
    let symbol: String
    let pose: MascotPose
    @ViewBuilder let description: Description
    @ViewBuilder let actions: Actions

    @Environment(AppModel.self) private var app
    @Environment(\.roomForMascot) private var room
    @Environment(\.dynamicTypeSize) private var textSize

    private var showsMascot: Bool {
        app.mascot.showsIllustrations && room != .none && !textSize.isAccessibilitySize
    }

    var body: some View {
        content
            // On the Mac it would only be as tall as its text, and a bar above it would come down to it.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        if showsMascot {
            // The text matters more than the picture where a window is low.
            ViewThatFits(in: .vertical) {
                if room == .page { page { picture(height: 180) } }
                page { picture(height: 110) }
                page { Image(systemName: symbol) }
            }
        } else {
            page { Image(systemName: symbol) }
        }
    }

    private func page(@ViewBuilder icon: () -> some View) -> some View {
        ContentUnavailableView {
            Label { Text(title) } icon: { icon() }
        } description: {
            description.foregroundStyle(.quiet)
        } actions: {
            actions
        }
    }

    private func picture(height: CGFloat) -> some View { MascotPicture(pose).frame(height: height) }
}

extension BlankPage where Description == Text?, Actions == EmptyView {
    init(
        _ title: LocalizedStringResource, symbol: String, pose: MascotPose, description: LocalizedStringResource? = nil
    ) {
        self.init(title: title, symbol: symbol, pose: pose) { description.map { Text($0) } } actions: {}
    }
}

/// How much of a page is there for the mascot.
enum MascotRoom {
    case page
    /// The page begins with a cover and a title, and the text would end up below the window.
    case belowHeader
    /// Panels and small sheets, which keep their symbols.
    case none
}

extension EnvironmentValues {
    @Entry var roomForMascot = MascotRoom.page
}
