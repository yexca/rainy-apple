import RainyScreens
import SwiftUI

/// Changes the name and the description of a playlist, and who sees it.
struct PlaylistDetailsForm: View {
    @Bindable var form: PlaylistForm
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $form.name)
                        .labelsHidden()
                } header: {
                    Text("Name")
                } footer: {
                    if let problem = form.nameProblem { PlaylistFormProblem(problem: problem) }
                }
                Section {
                    TextField("Description", text: $form.comment, prompt: Text("Optional"), axis: .vertical)
                        .lineLimit(3...8)
                        .labelsHidden()
                } header: {
                    Text("Description")
                } footer: {
                    if let problem = form.commentProblem { PlaylistFormProblem(problem: problem) }
                }
                Section {
                    Toggle("Public", isOn: $form.isPublic)
                } footer: {
                    Text("Everyone on this server can see and play a public playlist.")
                }
            }
            .formStyle(.grouped)
            .disabled(form.isSaving)
            .navigationTitle("Edit Playlist")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .disabled(form.isSaving)
                        .inBar()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await form.model.save(form, with: account) { dismiss() } } }
                        .disabled(!form.isValid || form.isSaving)
                        .confirmsInCover()
                }
            }
        }
        // What was typed should not go away with a careless swipe.
        .interactiveDismissDisabled(form.isChanged || form.isSaving)
        #if os(macOS)
        .frame(width: 460, height: 420)
        #endif
        .showsNotices()
        // The window cannot ask while it shows this form.
        .signsInAgain()
    }
}
