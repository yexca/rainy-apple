import Foundation
import RainyPlayer

/// Keeps what the listener chose in the settings. It belongs to the device, not to an account.
@MainActor
struct SettingsStore {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    var settings: PlayerSettings {
        get { stored("playerSettings") ?? PlayerSettings() }
        // The first value of an observation is the one that was just read.
        nonmutating set { if newValue != settings { store(newValue, as: "playerSettings") } }
    }

    var look: LookSettings {
        get { stored("lookSettings") ?? LookSettings() }
        nonmutating set { store(newValue, as: "lookSettings") }
    }

    var mascot: MascotSettings {
        get { stored("mascotSettings") ?? MascotSettings() }
        nonmutating set { store(newValue, as: "mascotSettings") }
    }

    var downloads: DownloadSettings {
        get { stored("downloadSettings") ?? DownloadSettings() }
        nonmutating set { store(newValue, as: "downloadSettings") }
    }

    private func stored<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func store(_ value: some Encodable, as key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
