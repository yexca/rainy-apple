import RainyAPI
import RainyScreens
import SwiftUI

struct SignInHeader: View {
    let model: SignInModel
    @ScaledMetric(relativeTo: .largeTitle) private var pictureSize = 96

    var body: some View {
        VStack(spacing: 12) {
            Image(.mascot)
                .resizable()
                .scaledToFit()
                .frame(width: min(pictureSize, 140))
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var title: LocalizedStringResource {
        if model.renewed != nil { "Sign In Again" } else { "Welcome to Rainy" }
    }

    private var subtitle: LocalizedStringResource {
        switch model.step {
        case .address: "Connect to your music server."
        case .password where model.renewed != nil:
            "Your session has ended. The music and the queue stay where they are."
        case .password: "Sign in to your music library."
        case .code: "Enter the 6-digit code from your authenticator app."
        }
    }
}
