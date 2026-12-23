import Foundation
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyScreens

@MainActor
final class StationTests {
    private let rainy: FakeRainy
    private let account: Account
    private let directory = URL.forOneTest
    private let station = RadioStation(id: "r1", name: "Rain", streamUrl: "http://127.0.0.1:9/rain")

    init() async throws {
        rainy = try await FakeRainy()
        account = try await .signedIn(to: rainy, directory: directory)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    @Test func stationsStandByTheirName() async throws {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/radios" else { return false }
                try await reply.send(json: """
                    [{"id": "a", "name": "Wave 10"}, {"id": "b", "name": "wave 9"}, {"id": "c", "name": "Drizzle"}]
                    """)
                return true
            }
        }
        #expect(try await account.stations().map(\.id) == ["c", "b", "a"])
    }

    @Test func aStationPlaysAloneAndThenIsPausedAndGoesOn() {
        account.play(FakeRainy.tracks)
        #expect(!account.isCurrent(station))
        account.toggle(station)
        #expect(account.player.queue.map(\.content) == [.station(station)])
        #expect(account.player.isPlaying)
        #expect(account.isCurrent(station))
        account.toggle(station)
        #expect(!account.player.isPlaying)
        #expect(account.isCurrent(station))
        account.toggle(station)
        #expect(account.player.isPlaying)
    }

    /// Somebody corrected the address, because the old one did not work.
    @Test func aStationWithANewAddressPlaysFromThere() {
        account.toggle(station)
        var corrected = station
        corrected.name = "Rain FM"
        #expect(account.isCurrent(corrected))
        corrected.streamUrl = "http://127.0.0.1:9/other"
        #expect(!account.isCurrent(corrected))
        account.toggle(corrected)
        #expect(account.player.queue.map(\.content) == [.station(corrected)])
        #expect(account.player.isPlaying)
    }

    @Test(arguments: [
        ("https://radio.example/about", true), ("HTTP://radio.example", true), ("", false), ("radio.example", false),
        ("javascript:alert(1)", false), ("file:///etc/hosts", false), ("mailto:dj@radio.example", false),
        ("https://", false),
    ])
    func onlyAWebAddressIsAHomepage(address: String, isHomepage: Bool) {
        var station = station
        station.homepageUrl = address
        #expect((station.homepage != nil) == isHomepage)
    }

    @Test func aStationSaysWhoseItIs() {
        var station = station
        #expect(station.host == "127.0.0.1")
        station.homepageUrl = "https://radio.example/about"
        #expect(station.host == "radio.example")
        (station.homepageUrl, station.streamUrl) = ("", "")
        #expect(station.host == nil)
    }

    @Test func aNameAlwaysHasTheSameColor() {
        var shouting = station
        shouting.name = "RAIN"
        #expect(station.hue == 107.0 / 360)
        #expect(shouting.hue == station.hue)
    }
}
