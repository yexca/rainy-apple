import RainyModel
import RainyScreens
import SwiftUI

/// The members of a group, or the groups of a member.
struct PeopleSection: View {
    let title: LocalizedStringResource
    let people: [ArtistMember]

    var body: some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title)
                ForEach(people) { person in
                    if person.hasPage {
                        NavigationLink(value: Destination.artist(person.id)) {
                            ArtistLabel(artist: person.artist)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    } else {
                        ArtistLabel(artist: person.artist)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
