import Foundation
import Testing
@testable import RainyModel
@testable import RainyScreens

struct ShowTests {
    private func episode(_ id: String, _ date: String = "", year: Int = 0) -> Track {
        var track = Track(id: Track.ID(id))
        (track.date, track.year, track.program) = (date, year, true)
        return track
    }

    private func ids(_ episodes: [Track]) -> [String] { episodes.map(\.id.rawValue) }

    @Test func episodesStandByTheirDate() {
        let show = Show([
            episode("none"), episode("new", "2024-01-02"), episode("year", year: 2023), episode("same day", "20230504"),
            episode("later that day", "2023-05-04"), episode("old", "2023-03"),
        ])
        #expect(ids(show.episodes) == ["year", "old", "same day", "later that day", "new", "none"])
        #expect(show.years.map(\.number) == [2023, 2024, nil])
        #expect(show.years.map(\.episodes.count) == [4, 1, 1])
        #expect(show.years.flatMap(\.episodes) == show.episodes)
        #expect(show.span == 2023...2024)
        #expect(show.hasSeveralYears)
        #expect(show.date(of: show.episodes[1]) == PartialDate(year: 2023, month: 3))
        #expect(show.date(of: show.episodes[5]) == nil)
    }

    @Test func withoutAMonthTheAlbumsOrderStays() {
        let show = Show([episode("b", year: 2024), episode("a", "2023"), episode("c")])
        #expect(ids(show.episodes) == ["b", "a", "c"])
        #expect(!show.isDated)
        #expect(show.span == nil)
    }

    @Test func oneYearNeedsNoTitle() {
        let show = Show([episode("a", "2023-05-04"), episode("b")])
        #expect(show.isDated)
        #expect(!show.hasSeveralYears)
    }

    @Test func aShowWithoutEpisodes() {
        #expect(Show([]).episodes.isEmpty)
        #expect(!Show([]).isDated)
    }
}

struct ProgramShowProgressTests {
    @Test(arguments: [
        (3, 0, 0, ProgramShow.Progress.open), (3, 2, 0, .open), (3, 2, 1, .inProgress(episodes: 1)),
        (3, 3, 0, .allPlayed), (0, 0, 0, .open),
    ])
    func whatACardSays(episodes: Int, played: Int, inProgress: Int, progress: ProgramShow.Progress) throws {
        let show = try #require(try JSONDecoder().decode([ProgramShow].self, from: Data("""
            [{"id": "s1", "episodes": \(episodes), "played": \(played), "inProgress": \(inProgress)}]
            """.utf8)).first)
        #expect(show.progress == progress)
    }
}
