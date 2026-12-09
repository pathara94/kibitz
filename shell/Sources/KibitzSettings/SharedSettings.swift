import Foundation

/// The unified Shell app's (ticket #16) single in-memory source of truth
/// for `Settings`, replacing each of the three now-merged executables
/// independently polling `~/.kibitz/settings.json` on its own timer.
/// `update` persists through to disk (so the chosen settings still survive
/// a restart, the same on-disk format `SettingsStore` always used) and
/// notifies every subscriber synchronously, in the same call -- so a
/// change made in the Settings panel reaches the glance scheduler and the
/// mic-activation controller immediately, not on their next poll tick.
public final class SharedSettings {
    private let path: String
    private var observers: [(Settings) -> Void] = []

    public private(set) var current: Settings

    public init(path: String = SettingsStore.defaultPath) {
        self.path = path
        self.current = SettingsStore.load(from: path)
    }

    /// Registers `observer` to be called on every future `update` with the
    /// new `Settings` value. Does not call `observer` with the current
    /// value immediately -- a caller that needs that should read `current`
    /// directly right after subscribing.
    public func subscribe(_ observer: @escaping (Settings) -> Void) {
        observers.append(observer)
    }

    /// Persists `newSettings` to disk, updates `current`, then calls every
    /// subscriber with `newSettings`, in that order -- so a subscriber that
    /// reads `current` from inside its own callback always sees the value
    /// it was just notified of.
    public func update(_ newSettings: Settings) throws {
        try SettingsStore.save(newSettings, to: path)
        current = newSettings
        for observer in observers {
            observer(newSettings)
        }
    }
}
