import Foundation
import RainyModel

/// The songs of a playlist while the listener arranges them. The server hears of it when they are done.
public struct PlaylistEdit: Equatable, Sendable {
    public enum Direction: Sendable { case up, down }

    public private(set) var rows: [PlaylistRow]
    /// The songs when the listener began.
    let original: [Track.ID]

    init(_ rows: [PlaylistRow]) {
        self.rows = rows
        original = rows.map(\.track.id)
    }

    /// Two places of one song that changed with each other are no change.
    var isChanged: Bool { rows.map(\.track.id) != original }

    /// Puts rows before the one at `target`, counted while all of them are still in their old place.
    public mutating func move(_ offsets: IndexSet, before target: Int) {
        rows.moveSubranges(RangeSet(offsets, within: rows), to: target)
    }

    public mutating func remove(_ id: PlaylistRow.ID) { rows.removeAll { $0.id == id } }

    // MARK: One step, for who cannot drag

    public func canMove(_ id: PlaylistRow.ID, _ direction: Direction) -> Bool {
        switch direction {
        case .up: rows.first.map { $0.id != id } ?? false
        case .down: rows.last.map { $0.id != id } ?? false
        }
    }

    public mutating func move(_ id: PlaylistRow.ID, _ direction: Direction) {
        guard canMove(id, direction), let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows.swapAt(index, direction == .up ? index - 1 : index + 1)
    }
}
