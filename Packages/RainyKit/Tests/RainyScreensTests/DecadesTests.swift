import Foundation
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyScreens

/// The years that a list of the server can be narrowed down to.
@Suite(.ownDirectory)
@MainActor
struct DecadesTests {
    private let rainy: FakeRainy
    private let account: Account
    private let filter = ListFilterModel()

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy)
    }

    /// The server has an item from each of these years.
    private func answer(_ path: String, years: [Int]) {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == path, request.query["sort"] == "year" else { return false }
                let range = (Int(request.query["fromYear"] ?? "") ?? 0)...(Int(request.query["toYear"] ?? "") ?? 9999)
                let found = years.filter(range.contains)
                let first = request.query["order"] == "asc" ? found.min() : found.max()
                let items = first.map { #"{"id": "x", "year": \#($0)}"# } ?? ""
                try await reply.send(json: #"{"items": [\#(items)], "total": \#(found.count)}"#)
                return true
            }
        }
    }

    @Test(arguments: [("/api/albums", GenreUse.albums), ("/api/tracks", .songs)])
    func theyReachFromTheFirstYearToTheLast(path: String, use: GenreUse) async {
        // A tag can have a year that is none.
        answer(path, years: [0, 19, 1987, 2003, 20_031])
        await filter.loadDecades(for: use, from: account)
        #expect(filter.decades.value?.map(\.start) == [2000, 1990, 1980])
        #expect(filter.decades.value?.last?.years == [1989, 1988, 1987])
    }

    @Test func aLibraryWithoutYearsHasNone() async {
        answer("/api/albums", years: [0])
        await filter.loadDecades(for: .albums, from: account)
        #expect(filter.decades.value == [])
    }
}
