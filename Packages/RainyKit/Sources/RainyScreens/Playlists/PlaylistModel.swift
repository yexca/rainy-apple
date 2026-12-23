import Observation
import RainyAPI
import RainyModel

/// The page of a playlist and the changes the listener makes to it. `Navigator` keeps it while the page is open.
///
/// The server replaces and removes songs without asking whether the playlist is still the one the listener saw. So each
/// change of the songs looks first, and changes follow each other.
@MainActor @Observable
public final class PlaylistModel {
    public let id: Playlist.ID
    public let loader = Loader<PlaylistDetail>()
    /// The songs while the listener arranges them, and nil at other times.
    public var edit: PlaylistEdit?
    /// The listener moved or removed songs, and the server does not have that yet.
    var isHalfArranged: Bool { edit?.isChanged == true }
    /// A change of the songs is on its way.
    public var isSaving: Bool { isSendingOrder || removal != nil }

    /// Songs that leave the playlist. They are gone from the page at once.
    private struct Removal {
        /// What the server has.
        var rows: [PlaylistRow]
        var wanted: Set<PlaylistRow.ID>

        var left: [PlaylistRow] { rows.filter { !wanted.contains($0.id) } }
    }

    private enum Outcome { case done, changedElsewhere, failed }

    private var isSendingOrder = false
    private var removal: Removal?

    public init(_ id: Playlist.ID) { self.id = id }

    public var rows: [PlaylistRow] { removal?.left ?? loader.value?.rows ?? [] }

    public func load(from account: Account) async {
        await loader.update(to: account.playlistsVersion) { [id] () async throws(APIError) in
            try await account.send(.playlist(id))
        }
    }

    /// Only the server knows who may change a playlist: an administrator may, too.
    public func canChange(with account: Account) -> Bool { !account.isReadOnly && loader.value?.readonly == false }

    // MARK: Changes

    public func makeForm() -> PlaylistForm? { loader.value.map { PlaylistForm($0.playlist, of: self) } }

    /// - Returns: Whether the server has what is in the form now.
    public func save(_ form: PlaylistForm, with account: Account) async -> Bool {
        guard form.isValid, !form.isSaving else { return false }
        guard let changes = form.changes else { return true }
        form.isSaving = true
        defer { form.isSaving = false }
        do {
            let playlist = try await account.send(.updatePlaylist(
                id, name: changes.name, comment: changes.comment, isPublic: changes.isPublic
            ))
            if var detail = loader.value {
                detail.playlist = playlist
                loader.replace(with: detail)
            }
            account.playlistsChanged()
            return true
        } catch {
            account.say(.failed(error))
            return false
        }
    }

    public func startEditing() { edit = PlaylistEdit(rows) }

    /// Sends the new order. When that fails, the listener can try again.
    public func finishEditing(with account: Account) async {
        guard let edit, !isSaving else { return }
        guard edit.isChanged else { return self.edit = nil }
        isSendingOrder = true
        defer { isSendingOrder = false }
        let tracks = edit.rows.map(\.track)
        let outcome = await change(
            edit.original, to: tracks, by: .setTracks(tracks.map(\.id), of: id), with: account
        )
        if outcome != .failed { self.edit = nil }
    }

    public func remove(_ row: PlaylistRow.ID, with account: Account) async {
        guard rows.contains(where: { $0.id == row }) else { return }
        guard removal == nil else {
            // Whoever is sending sees this when the change before is done.
            removal?.wanted.insert(row)
            return
        }
        removal = Removal(rows: rows, wanted: [row])
        while let now = removal, !now.wanted.isEmpty {
            let left = now.left
            let positions = now.rows.indices.filter { now.wanted.contains(now.rows[$0].id) }
            let outcome = await change(
                now.rows.map(\.track.id), to: left.map(\.track),
                by: .removeTracks(at: positions, from: id), with: account
            )
            guard outcome == .done else {
                removal = nil
                // Without an answer, nobody knows whether they are still there.
                if outcome == .failed { await loader.reload() }
                return
            }
            removal?.rows = left
            removal?.wanted.subtract(now.wanted)
        }
        removal = nil
    }

    /// Sends a change of the songs, unless they are no longer the ones that the listener saw.
    private func change(
        _ seen: [Track.ID], to tracks: [Track], by endpoint: Endpoint<Playlist>, with account: Account
    ) async -> Outcome {
        do {
            var detail = try await account.send(.playlist(id))
            let there = detail.tracks.map(\.id)
            let isDone = there == tracks.map(\.id)
            guard isDone || there == seen else {
                loader.replace(with: detail)
                account.playlistsChanged()
                account.say(.playlistChangedElsewhere)
                return .changedElsewhere
            }
            // It is done already when only the answer to an earlier try was lost.
            if !isDone {
                detail.playlist = try await account.send(endpoint)
                detail.tracks = tracks
            }
            loader.replace(with: detail)
            account.playlistsChanged()
            return .done
        } catch {
            account.say(.failed(error))
            return .failed
        }
    }
}
