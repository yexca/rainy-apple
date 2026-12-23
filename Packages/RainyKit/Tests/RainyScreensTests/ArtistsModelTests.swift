import Foundation
import RainyAPI
import RainyModel
import Testing
@testable import KitSupport
@testable import RainyModel
@testable import RainyScreens

/// Names decide the letters, and a filter or another order takes them away.
@MainActor
struct ArtistsModelTests {
    private let directory = URL.forOneTest
    private let byName = ArtistSort.name.query(.ascending)
    private let model = ArtistsModel()

    private func signIn(to rainy: FakeRainy) async throws -> Account {
        rainy.change { state in
            state.artists = [("Anna", 1), ("Ben", 9), ("Bert", 5)].map { name, albums in
                var artist = Artist(id: EntityID(name))
                (artist.name, artist.indexKey, artist.albumCount) = (name, String(name.prefix(1)), albums)
                return artist
            }
        }
        return try await .signedIn(to: rainy, directory: directory)
    }

    private var letters: [String]? {
        if case .letters(let sections)? = model.content { sections.map(\.letter) } else { nil }
    }

    private var listed: [String]? {
        model.content == .list ? model.list.items.map(\.name) : nil
    }

    @Test func lettersOnlyByNameAndWithoutAFilter() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let rainy = try await FakeRainy()
        let account = try await signIn(to: rainy)
        #expect(model.content == nil)

        await model.load(byName, from: account)
        #expect(letters == ["A", "B"])
        await model.load(ArtistSort.name.query(.descending), from: account)
        #expect(letters == ["B", "A"])
        await model.load(ArtistSort.name.query(.ascending, filter: ListFilter(text: "be")), from: account)
        #expect(listed == ["Ben", "Bert"])
        await model.load(ArtistSort.albumCount.query(.descending), from: account)
        #expect(listed == ["Ben", "Bert", "Anna"])
        await model.load(byName, from: account)
        #expect(letters == ["A", "B"])
    }

    @Test func whatIsThereStaysUntilTheNextIsThere() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let rainy = try await FakeRainy()
        let account = try await signIn(to: rainy)
        await model.load(byName, from: account)

        rainy.change { state in
            state.intercept = { _, reply in
                try await reply.send(500, json: #"{"error":{"code":"internal","message":""}}"#)
                return true
            }
        }
        await model.load(ArtistSort.albumCount.query(.descending), from: account)
        #expect(letters == ["A", "B"])
        #expect(model.error != nil)

        // Trying again leads to what the listener wanted.
        rainy.change { $0.intercept = nil }
        await model.reload()
        #expect(listed == ["Ben", "Bert", "Anna"])
        #expect(model.error == nil)
    }

    @Test func goingBackLeavesTheErrorBehind() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let rainy = try await FakeRainy()
        let account = try await signIn(to: rainy)
        await model.load(byName, from: account)
        rainy.change { state in
            state.intercept = { _, reply in
                try await reply.send(500, json: #"{"error":{"code":"internal","message":""}}"#)
                return true
            }
        }
        await model.load(ArtistSort.name.query(.descending), from: account)
        #expect(letters == ["A", "B"])
        #expect(model.error != nil)
        await model.load(byName, from: account)
        #expect(letters == ["A", "B"])
        #expect(model.error == nil)
    }
}
