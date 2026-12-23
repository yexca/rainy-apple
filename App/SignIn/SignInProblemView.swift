import RainyScreens
import SwiftUI

struct SignInProblemView: View {
    let problem: SignInProblem

    var body: some View {
        Label {
            Text(problem.message)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: problem, initial: true) {
            AccessibilityNotification.Announcement(String(localized: problem.message)).post()
        }
    }
}
