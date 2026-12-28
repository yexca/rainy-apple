import RainyScreens
import SwiftUI

struct RecentSearchesView: View {
    let choose: (String) -> Void
    @Environment(Account.self) private var account

    var body: some View {
        if account.searches.texts.isEmpty {
            ContentUnavailableView("Search Your Library", systemImage: "magnifyingglass")
        } else {
            PageList {
                PageSection {
                    ForEach(account.searches.texts, id: \.self) { text in
                        Button { choose(text) } label: {
                            Label(text, systemImage: "clock.arrow.circlepath")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .swipeActions { removeButton(text) }
                        .contextMenu { removeButton(text) }
                    }
                } title: {
                    Text("Recent Searches").foregroundStyle(.sectionTitle)
                } accessory: {
                    Button("Clear") { account.searches.clear() }
                        .buttonStyle(.borderless)
                }
                CompanionRoom()
            }
        }
    }

    private func removeButton(_ text: String) -> some View {
        Button("Remove", systemImage: "trash", role: .destructive) { account.searches.remove(text) }
    }
}
