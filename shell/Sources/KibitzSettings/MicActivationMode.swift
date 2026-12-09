import Foundation

/// The tri-state mic-activation setting (ticket #13), per
/// kibitz-v0-spec.md's "Mic activation is a tri-state setting" decision:
/// double-tap Fn (the default), long-press Fn, or live/open-mic mode with
/// voice-activity detection. `Codable` so it round-trips through
/// `SettingsStore`'s JSON file; `String` raw values keep the persisted
/// JSON human-readable, consistent with this project's other on-disk
/// formats (e.g. the allowlist YAML).
public enum MicActivationMode: String, Codable, Equatable, CaseIterable {
    case doubleTapFn
    case longPressFn
    case liveMic
}
