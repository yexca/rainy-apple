import SwiftUI

/// A picture of the mascot, as large as there is room. It is decorative: what it stands for is always said in words,
/// too.
struct MascotPicture: View {
    private let picture: ImageResource

    init(_ picture: ImageResource) { self.picture = picture }
    init(_ pose: MascotPose) { picture = pose.picture }

    var body: some View {
        Image(picture)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
