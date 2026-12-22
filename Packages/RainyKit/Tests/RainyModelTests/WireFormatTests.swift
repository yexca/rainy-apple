import Foundation
import RainyModel
import Testing

/// The app outlives server versions: what it does not find gets a default, what it does not know is ignored.
struct WireFormatTests {
    @Test func missingAndNullFieldsGetDefaults() throws {
        let track = try decode(Track.self, #"{"id": "t1", "genres": null, "newField": {"a": 1}}"#)
        #expect(track == Track(id: "t1"))
    }

    @Test func anEntityNeedsItsId() {
        #expect(throws: DecodingError.self) { try decode(Track.self, #"{"title": "Rain"}"#) }
    }

    @Test func aWrongTypeIsAnError() {
        #expect(throws: DecodingError.self) { try decode(Track.self, #"{"id": "t1", "duration": "long"}"#) }
    }

    @Test func zeroTimesAndEmptyIdsMeanNone() throws {
        let json = #"{"id": "t1", "playedAt": 0, "starredAt": null, "albumId": "", "artistId": "a1"}"#
        let track = try decode(Track.self, json)
        #expect(track.playedAt == nil)
        #expect(track.starredAt == nil)
        #expect(track.albumId == nil)
        #expect(track.artistId == "a1")
    }

    @Test func storedModelsReadBackTheSame() throws {
        var track = Track(id: "t1")
        track.title = "Rain"
        track.albumId = "al1"
        track.starredAt = Date(millisecondsSince1970: 1_700_000_000_123)
        track.rgTrackGain = -3.5
        #expect(try JSONDecoder().decode(Track.self, from: JSONEncoder().encode(track)) == track)
    }

    @Test func unknownCodesAreKept() throws {
        let picks = try decode(SongPicks.self, #"{"reasons": {"t1": {"kind": "newMoon"}}}"#)
        #expect(picks.reasons?["t1"]?.kind.rawValue == "newMoon")
        #expect(try decode(Lyrics.self, #"{"source": "online"}"#).source.rawValue == "online")
    }

    @Test func queueUpdatesUseTheServersNames() throws {
        let update = ServerQueueUpdate(
            trackIds: ["t1", "t2"], segments: [0, 3], currentId: "t2", currentIndex: 1, positionMs: 61_000
        )
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(update)) as? NSDictionary
        #expect(json == [
            "trackIds": ["t1", "t2"], "segments": [0, 3], "currentId": "t2", "currentIndex": 1, "positionMs": 61_000,
        ])
    }

    private func decode<Model: Decodable>(_ type: Model.Type, _ json: String) throws -> Model {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }
}
