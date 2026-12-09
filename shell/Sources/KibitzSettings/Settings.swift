import Foundation

/// The settings panel's (ticket #13) full tunable state: glance-interval
/// bounds, cooldown duration, and mic-activation mode. `Codable` so
/// `SettingsStore` can persist it as JSON at `~/.kibitz/settings.json`,
/// consistent with this project's `~/.kibitz/` convention for other
/// per-user state (`allowlist.yaml`, the `run/` socket dir).
///
/// Every process that cares about one of these fields (`kibitz-menubar`
/// writes it; `kibitz-glance-loop` and `kibitz-voice-input` read it) reads
/// the *whole* struct rather than a field at a time, since the three Shell
/// executables are separate processes (see this ticket's report) and a
/// single shared file is the cross-process propagation mechanism.
public struct Settings: Codable, Equatable {
    /// Defaults mirror kibitz-v0-spec.md's Cadence defaults (~2-8 minute
    /// glance interval, ~10 minute cooldown) and Mic activation decision
    /// (double-tap Fn is the default mode).
    public static let defaultGlanceIntervalMinSeconds: Double = 120
    public static let defaultGlanceIntervalMaxSeconds: Double = 480
    public static let defaultCooldownDurationSeconds: Double = 600
    public static let defaultMicActivationMode: MicActivationMode = .doubleTapFn

    public var glanceIntervalMinSeconds: Double
    public var glanceIntervalMaxSeconds: Double
    public var cooldownDurationSeconds: Double
    public var micActivationMode: MicActivationMode

    public init(
        glanceIntervalMinSeconds: Double = Settings.defaultGlanceIntervalMinSeconds,
        glanceIntervalMaxSeconds: Double = Settings.defaultGlanceIntervalMaxSeconds,
        cooldownDurationSeconds: Double = Settings.defaultCooldownDurationSeconds,
        micActivationMode: MicActivationMode = Settings.defaultMicActivationMode
    ) {
        self.glanceIntervalMinSeconds = glanceIntervalMinSeconds
        self.glanceIntervalMaxSeconds = glanceIntervalMaxSeconds
        self.cooldownDurationSeconds = cooldownDurationSeconds
        self.micActivationMode = micActivationMode
    }

    /// The spec's Cadence/mic-activation defaults, used whenever no
    /// settings file exists yet or the existing one can't be parsed
    /// (`SettingsStore.load`'s fail-safe fallback).
    public static let `default` = Settings()

    /// Guards against a hand-edited (or otherwise valid-JSON but
    /// nonsensical) settings file -- a non-positive duration, or a
    /// swapped/inverted glance-interval range -- that would otherwise
    /// silently defeat Cooldown (a non-positive `cooldownDurationSeconds`
    /// makes `JudgeLoop.in_cooldown` permanently `false`) or crash
    /// `Double.random(in:)` downstream in `kibitz-glance-loop`'s
    /// `GlanceScheduler`. Falls back field-by-field to that field's
    /// default rather than discarding the whole struct, so one bad field
    /// doesn't throw away every other valid setting. Called by
    /// `SettingsStore.load`, so every reader of a settings file already
    /// on disk gets a settings value, never values this struct itself
    /// considers invalid.
    func sanitized() -> Settings {
        var result = self
        if result.glanceIntervalMinSeconds <= 0 {
            result.glanceIntervalMinSeconds = Settings.defaultGlanceIntervalMinSeconds
        }
        if result.glanceIntervalMaxSeconds <= 0 {
            result.glanceIntervalMaxSeconds = Settings.defaultGlanceIntervalMaxSeconds
        }
        if result.glanceIntervalMinSeconds > result.glanceIntervalMaxSeconds {
            swap(&result.glanceIntervalMinSeconds, &result.glanceIntervalMaxSeconds)
        }
        if result.cooldownDurationSeconds <= 0 {
            result.cooldownDurationSeconds = Settings.defaultCooldownDurationSeconds
        }
        return result
    }
}
