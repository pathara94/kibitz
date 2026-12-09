import Foundation

/// Builds the `settings_update` NDJSON-ready message (per
/// `docs/design/ipc-protocol.md`, ticket #13) carrying a changed cooldown
/// duration to the Brain, in the `[String: Any]` shape
/// `KibitzIPC.NDJSONConnection.send` expects. Pure -- no socket I/O here,
/// same precedent as `KibitzVoice.UserReplyMessage`.
public enum SettingsUpdateMessage {
    public static func build(cooldownDurationSeconds: Double) -> [String: Any] {
        return [
            "type": "settings_update",
            "cooldown_duration_seconds": cooldownDurationSeconds,
        ]
    }
}
