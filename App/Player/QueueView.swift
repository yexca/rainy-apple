import RainyPlayer
import RainyScreens
import SwiftUI

/// What plays next. Rows can be dragged, removed, and tapped.
struct QueueView: View {
    @Environment(Account.self) private var account

    private var player: PlayerStore { account.player }
    private var upcoming: [QueueEntry] {
        guard let index = player.currentIndex else { return player.queue }
        return Array(player.queue.dropFirst(index + 1))
    }

    var body: some View {
        let upcoming = upcoming
        List {
            if let current = player.current {
                PageSection {
                    QueueRow(entry: current, isCurrent: true) { player.togglePlayPause() }
                } title: {
                    Text("Now Playing").foregroundStyle(.sectionTitle)
                }
                .listRowBackground(Color.clear)
                #if os(macOS)
                .listRowSeparator(.hidden)
                .listSectionSeparator(.hidden)
                #endif
            }
            PageSection {
                ForEach(upcoming) { entry in
                    QueueRow(entry: entry, isCurrent: false) { player.jump(to: entry.id) }
                        .contextMenu {
                            Button("Remove", systemImage: "trash", role: .destructive) { player.remove([entry.id]) }
                            if let track = entry.track {
                                Divider()
                                SongActions(track: track, entry: entry)
                            }
                        }
                }
                .onDelete { player.remove(ids($0, in: upcoming)) }
                .onMove { from, to in
                    player.move(ids(from, in: upcoming), before: to < upcoming.count ? upcoming[to].id : nil)
                }
                if upcoming.isEmpty {
                    Text(player.awaitsSongs ? "Finding more songs like this…" : "Nothing Up Next")
                        .foregroundStyle(.quiet)
                }
            } title: {
                QueueTitle(count: upcoming.count)
            } accessory: {
                QueueButtons(player: player, isEmpty: upcoming.isEmpty)
            }
            .listRowBackground(Color.clear)
            #if os(macOS)
            .listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)
            #endif
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(macOS)
        // The margin that lists have on iOS.
        .safeAreaPadding(.horizontal, 8)
        #endif
    }

    private func ids(_ offsets: IndexSet, in entries: [QueueEntry]) -> Set<QueueEntry.ID> {
        Set(offsets.map { entries[$0].id })
    }
}
