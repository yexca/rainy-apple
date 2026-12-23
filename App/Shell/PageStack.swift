import RainyScreens
import SwiftUI

/// One place with the pages opened on top of it.
struct PageStack: View {
    let place: Place
    @Environment(Navigator.self) private var navigator

    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack(path: $navigator[path: place]) {
            PlaceView(place: place)
                .playerSurroundings()
                // Not around the stack: on a Mac, a page opened on top would be without them.
                .navigationDestination(for: Destination.self) { destination in
                    DestinationView(destination: destination, place: place).playerSurroundings()
                }
        }
        .fillsTouchArea()
    }
}
