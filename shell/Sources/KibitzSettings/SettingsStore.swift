import Foundation

/// Loads/saves `Settings` as JSON at a given file path -- the cross-process
/// propagation mechanism named in this ticket's report: rather than
/// unifying the three persistent Shell executables (`kibitz-menubar`,
/// `kibitz-glance-loop`, `kibitz-voice-input`) into one process (a real but
/// out-of-scope future refactor), each process reads this same file
/// directly, polling it on its own short timer for live-reload, and
/// `kibitz-menubar`'s settings panel writes through it immediately on any
/// change.
public enum SettingsStore {
    /// `~/.kibitz/settings.json`, consistent with this project's
    /// `~/.kibitz/` convention (`allowlist.yaml`, the `run/` socket dir).
    public static let defaultPath = NSHomeDirectory() + "/.kibitz/settings.json"

    /// Reads and decodes `Settings` from `path`. Never throws or crashes:
    /// a missing file or malformed JSON both fall back to
    /// `Settings.default` (per kibitz-v0-spec.md's Cadence defaults), so a
    /// corrupt settings file can't take down any of the Shell processes
    /// that read it on every poll tick.
    public static func load(from path: String) -> Settings {
        guard let data = FileManager.default.contents(atPath: path) else {
            return .default
        }
        guard let settings = try? JSONDecoder().decode(Settings.self, from: data) else {
            return .default
        }
        // `sanitized()` guards against a hand-edited file that parses as
        // valid JSON but carries nonsensical values (non-positive
        // durations, a swapped glance-interval range) -- see its doc
        // comment in Settings.swift.
        return settings.sanitized()
    }

    /// Encodes `settings` as JSON and writes it to `path`, creating the
    /// parent directory first if it doesn't exist yet (e.g. a fresh
    /// `~/.kibitz/` on first run). This is the write-through call the
    /// settings panel makes on every change -- the mechanism the other
    /// Shell processes' polling picks up, and what makes the selected
    /// settings (including mic-activation mode) persist across restarts.
    public static func save(_ settings: Settings, to path: String) throws {
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(settings)
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
