import RainyAPI
import RainyScreens
import SwiftUI

struct SignInHeader: View {
    let model: SignInModel
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var textSize
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var height
    private var isLow: Bool { height == .compact }
    #else
    private let isLow = false
    #endif

    private var showsMascot: Bool { app.mascot.showsIllustrations && !textSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 12) {
            if showsMascot {
                MascotPicture(.welcome)
                    .frame(height: isLow ? 90 : 130)
            }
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
