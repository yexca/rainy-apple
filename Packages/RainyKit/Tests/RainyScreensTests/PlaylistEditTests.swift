import Foundation
import Testing
@testable import KitSupport
@testable import RainyModel
@testable import RainyScreens

struct PlaylistEditTests {
    /// The first song is there twice.
    private var edit = PlaylistEdit(PlaylistDetail(["t1", "t2", "t1", "t3"]).rows)
    private var songs: [String] { edit.rows.map(\.track.id.rawValue) }

    @Test func everyPlaceIsItsOwn() {
        #expect(Set(edit.rows.map(\.id)).count == 4)
        #expect(!edit.isChanged)
    }

    @Test mutating func theSecondOfTheSameSongMoves() {
        let second = edit.rows[2].id
        edit.move(IndexSet(integer: 2), before: 4)
        #expect(songs == ["t1", "t2", "t3", "t1"])
        #expect(edit.rows[3].id == second)
        edit.move([0, 3], before: 2)
        #expect(songs == ["t2", "t1", "t1", "t3"])
    }

    @Test mutating func onlyTheRowThatWasMeantGoes() {
        edit.remove(edit.rows[2].id)
        #expect(songs == ["t1", "t2", "t3"])
        edit.remove(edit.rows[0].id)
        #expect(songs == ["t2", "t3"])
        #expect(edit.isChanged)
    }

    @Test mutating func aRowMovesStepByStep() {
        let row = edit.rows[2].id
        edit.move(row, .down)
        #expect(songs == ["t1", "t2", "t3", "t1"])
        #expect(!edit.canMove(row, .down))
        edit.move(row, .down)
        for _ in 0..<5 { edit.move(row, .up) }
        #expect(edit.rows.first?.id == row)
        #expect(!edit.canMove(row, .up))
        #expect(songs == ["t1", "t1", "t2", "t3"])
    }

    @Test mutating func thereAndBackIsNoChange() {
        edit.move(IndexSet(integer: 0), before: 4)
        #expect(edit.isChanged)
        edit.move(IndexSet(integer: 3), before: 0)
        #expect(!edit.isChanged)
    }
}

@MainActor
struct PlaylistFormTests {
    private let playlist = Playlist(id: "p1", name: "Rain", comment: "For grey days", public: false)
    private let model = PlaylistModel("p1")

    @Test func onlyWhatChangedIsSent() {
        var form = PlaylistForm(playlist, of: model)
        #expect(form.changes == nil)
        form.name = " Rain \n"
        #expect(form.changes == nil)
        form.isPublic = true
        #expect(form.changes == PlaylistForm.Changes(isPublic: true))
        form.comment = " "
        #expect(form.changes == PlaylistForm.Changes(comment: "", isPublic: true))
        form = PlaylistForm(playlist, of: model)
        form.name = " Snow "
        #expect(form.changes == PlaylistForm.Changes(name: "Snow"))
    }

    @Test func aNameIsNeeded() {
        let form = PlaylistForm(playlist, of: model)
        form.name = " \n"
        #expect(form.nameProblem == .missing)
        #expect(!form.isValid)
    }

    /// This flag is one character, two code points, and eight bytes.
    @Test func lengthsAreCodePoints() {
        let form = PlaylistForm(playlist, of: model)
        form.name = String(repeating: "🇯🇵", count: 100) + "  "
        #expect(form.nameProblem == nil)
        form.name = "a" + form.name
        #expect(form.nameProblem == .tooLong(limit: 200))
        form.name = "Rain"
        form.comment = String(repeating: "雨", count: 2000)
        #expect(form.isValid)
        form.comment += "雨"
        #expect(form.commentProblem == .tooLong(limit: 2000))
        #expect(!form.isValid)
    }
}

private extension PlaylistDetail {
    init(_ tracks: [String]) {
        let songs = tracks.map { #"{"id":"\#($0)"}"# }.joined(separator: ",")
        self = try! JSONDecoder().decode(Self.self, from: Data(#"{"id":"p1","tracks":[\#(songs)]}"#.utf8))
    }
}
