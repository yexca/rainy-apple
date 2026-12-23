import SwiftUI

/// A field that looks the same on every platform and is tall enough for a finger.
struct SignInTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
    }
}

extension TextFieldStyle where Self == SignInTextFieldStyle {
    static var signIn: SignInTextFieldStyle { SignInTextFieldStyle() }
}
