import RainyScreens
import SwiftUI

/// The fields of the current step and its buttons.
struct SignInForm: View {
    private enum Field: Hashable { case address, username, password, code }

    @Bindable var model: SignInModel
    @Environment(AppModel.self) private var app
    @FocusState private var focus: Field?
    @State private var isAskingToSignOut = false

    var body: some View {
        VStack(spacing: 16) {
            if model.step != .address, let server = model.server {
                ServerLabel(address: server)
            }
            VStack(spacing: 12) { fields }
                .textFieldStyle(.signIn)
            if let problem = model.problem {
                SignInProblemView(problem: problem)
            }
            Button(action: submit) {
                Text(model.step == .address ? "Continue" : "Sign In")
                    .opacity(model.isWorking ? 0 : 1)
                    .overlay { if model.isWorking { ProgressView().controlSize(.small) } }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Color(.prominentFill))
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canSubmit || model.isWorking || app.account?.isSigningOut == true)
            otherWay
                .disabled(model.isWorking)
        }
        .task(id: model.step) { focusFirstField() }
    }

    @ViewBuilder private var fields: some View {
        switch model.step {
        case .address:
            TextField("Server Address", text: $model.address, prompt: Text(verbatim: "music.example.com"))
                .focused($focus, equals: .address)
                .accessibilityLabel("Server Address")
                .textContentType(.URL)
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .submitLabel(.continue)
                .onSubmit(submit)
        case .password:
            if model.renewed == nil {
                TextField("Username", text: $model.username)
                    .focused($focus, equals: .username)
                    .accessibilityLabel("Username")
                    .textContentType(.username)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            } else {
                LabeledContent("Username", value: model.username)
            }
            SecureField("Password", text: $model.password)
                .focused($focus, equals: .password)
                .accessibilityLabel("Password")
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(submit)
        case .code:
            TextField("Verification Code", text: $model.code)
                .focused($focus, equals: .code)
                .accessibilityLabel("Verification Code")
                .textContentType(.oneTimeCode)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .monospacedDigit()
                .onSubmit(submit)
        }
    }

    @ViewBuilder private var otherWay: some View {
        if model.step == .code {
            Button("Back", action: model.goBack)
        } else if model.renewed != nil, let account = app.account {
            Button("Sign Out", role: .destructive) { isAskingToSignOut = true }
                .disabled(account.isSigningOut)
                .confirmsSignOut(of: account, isPresented: $isAskingToSignOut)
        } else if model.step == .password {
            Button("Use Another Server", action: model.goBack)
        }
    }

    private func submit() {
        Task {
            await model.submit()
            // Submitting takes the keyboard away.
            if model.problem != nil { focusFirstField() }
        }
    }

    private func focusFirstField() {
        focus = switch model.step {
        case .address: .address
        case .password: model.username.isEmpty ? .username : .password
        case .code: .code
        }
    }
}
