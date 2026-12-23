import Foundation
import RainyPlayer

/// Keeps what the listener chose for the player. It belongs to the device, not to an account.
@MainActor
struct SettingsStore {
    private static let key = "playerSettings"
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    var settings: PlayerSettings {
        get {
            let data = defaults.data(forKey: Self.key)
            return data.flatMap { try? JSONDecoder().decode(PlayerSettings.self, from: $0) } ?? PlayerSettings()
        }
        nonmutating set {
            // The first value of an observation is the one that was just read.
            guard newValue != settings, let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Self.key)
        }
    }
}
