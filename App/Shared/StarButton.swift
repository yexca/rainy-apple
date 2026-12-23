import RainyModel
import RainyScreens
import SwiftUI

/// Adds a song, an album, or an artist to the favorites. A demo server does not take that.
struct StarButton<Item: Starrable>: View where Item.ID == EntityID<Item> {
    let item: Item
    @Environment(Account.self) private var account

    private var isStarred: Bool { account.stars.isStarred(item) }

    var body: some View {
        if !account.isReadOnly {
            Button(isStarred ? "Remove from Favorites" : "Favorite", systemImage: isStarred ? "star.fill" : "star") {
                Task { await account.setStarred(item, !isStarred) }
            }
        }
    }
}
