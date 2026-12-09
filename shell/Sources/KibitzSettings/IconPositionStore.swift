import Foundation

/// Loads/saves the floating icon's dragged position (ticket #14) as JSON
/// at a given file path -- modeled on `SettingsStore`'s load/save shape
/// (fail-safe fallback on a missing/corrupt file, atomic write, parent
/// directory created on demand), but with no single canonical default
/// value to fall back to the way `SettingsStore.load` falls back to
/// `Settings.default`: a sensible default *position* depends on the
/// current screen size, which this library has no access to.
/// `FloatingIconController` is expected to fall back to its own computed
/// default (the historical bottom-right corner) whenever `load` returns
/// `nil`.
public enum IconPositionStore {
    /// `~/.kibitz/icon-position.json`, a sibling of `settings.json`,
    /// consistent with this project's `~/.kibitz/` convention
    /// (`allowlist.yaml`, `settings.json`, the `run/` socket dir).
    public static let defaultPath = NSHomeDirectory() + "/.kibitz/icon-position.json"

    /// Reads and decodes `IconPosition` from `path`. Never throws: a
    /// missing file (first run, or the icon has simply never been
    /// dragged yet) or malformed JSON both return `nil` rather than
    /// crash.
    public static func load(from path: String) -> IconPosition? {
        guard let data = FileManager.default.contents(atPath: path) else {
            return nil
        }
        return try? JSONDecoder().decode(IconPosition.self, from: data)
    }

    /// Encodes `position` as JSON and writes it to `path`, creating the
    /// parent directory first if it doesn't exist yet (the icon's first
    /// ever drag, on a fresh `~/.kibitz/`), atomically so a crash
    /// mid-write can't leave a half-written file for the next `load` to
    /// choke on.
    public static func save(_ position: IconPosition, to path: String) throws {
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(position)
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
