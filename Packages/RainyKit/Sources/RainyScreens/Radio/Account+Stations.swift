import Foundation
import RainyAPI
import RainyModel
import RainyPlayer

extension Account {
    /// The stations by name.
    public func stations() async throws(APIError) -> [RadioStation] {
        try await send(.radios).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Whether the player is at this station, playing or paused. With another address it is another stream.
    public func isCurrent(_ station: RadioStation) -> Bool {
        guard case .station(let current) = player.current?.content else { return false }
        return current.id == station.id && current.streamUrl == station.streamUrl
    }

    /// Plays a station. The one the player is at is paused, or goes on.
    public func toggle(_ station: RadioStation) {
        if isCurrent(station) { player.togglePlayPause() } else { play([QueueEntry(station)]) }
    }
}

extension RadioStation {
    /// Only what a web browser opens.
    public var homepage: URL? {
        guard let url = URL(string: homepageUrl), let scheme = url.scheme?.lowercased(), url.host() != nil else {
            return nil
        }
        return ["http", "https"].contains(scheme) ? url : nil
    }

    /// Whose station it is, as far as the addresses tell; nil when they are none.
    public var host: String? {
        [homepageUrl, streamUrl].lazy.compactMap { URL(string: $0)?.host() }.first { !$0.isEmpty }
    }

    /// 0..<1: the same color for the same name on every device.
    public var hue: Double {
        // FNV-1a. `Hasher` gives other numbers each time the app starts.
        let hash = name.lowercased().utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return Double(hash % 360) / 360
    }
}
