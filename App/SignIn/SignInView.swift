import RainyScreens
import SwiftUI

/// From the server's address to a signed-in account.
struct SignInView: View {
    @Environment(AppModel.self) private var app
    @State var model: SignInModel

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                SignInHeader(model: model)
                SignInForm(model: model)
                if let error = app.storeError, model.problem == nil {
                    SignInProblemView(problem: .notKept(error))
                }
            }
            .frame(maxWidth: 400)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
    }
}
