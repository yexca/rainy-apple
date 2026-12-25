import RainyAPI
import RainyScreens
import SwiftUI

struct AccountSettings: View {
    let account: Account
    @Environment(AppModel.self) private var app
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
                .confirmationDialog("Sign out of this server?", isPresented: $isAsking, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { Task { await app.signOut() } }
                } message: {
                    Text("The queue, covers, and recent searches on this device are removed.")
                }
        } header: {
            Text("Account")
                .foregroundStyle(.sectionTitle)
        }
        .task { version = try? await account.send(.status).version }
    }
}
