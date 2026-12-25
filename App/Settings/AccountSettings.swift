import RainyAPI
import RainyScreens
import SwiftUI

struct AccountSettings: View {
    let account: Account
    @State private var version: String?
    @State private var isAsking = false

    var body: some View {
        Section {
            LabeledContent("Username", value: account.credential.username)
            LabeledContent("Server", value: account.credential.address.url.absoluteString)
                .textSelection(.enabled)
            if let version { LabeledContent("Server Version", value: version) }
            Button("Sign Out", role: .destructive) { isAsking = true }
                .disabled(account.isSigningOut)
                .confirmsSignOut(of: account, isPresented: $isAsking)
        } header: {
            Text("Account")
                .foregroundStyle(.sectionTitle)
        }
        .task { version = try? await account.send(.status).version }
    }
}
