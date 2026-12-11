/// Ticket #28's seam: deciding whether an incoming Brain message is
/// `cooldown_started`/`cooldown_ended`, kept separate from `ChatBubbleContent`
/// (these never touch the chat bubble at all, only the floating icon's
/// countdown label) -- see `AmbientCheckIn.swift` for the same deliberate-
/// separate-type rationale applied to a different message kind.
public enum CooldownStatusMessage: Equatable {
    case started(durationSeconds: Double)
    case ended
}

public enum CooldownStatusContent {
    /// Returns a `CooldownStatusMessage` for a well-formed `cooldown_started`
    /// (`{"type": "cooldown_started", "duration_seconds": <number>}`) or
    /// `cooldown_ended` (`{"type": "cooldown_ended"}`) message, or `nil`
    /// for anything else -- a different message type, or a malformed
    /// `cooldown_started` missing/misshapen `duration_seconds`.
    public static func decide(from message: [String: Any]) -> CooldownStatusMessage? {
        switch message["type"] as? String {
        case "cooldown_started":
            guard let duration = message["duration_seconds"] as? Double else { return nil }
            return .started(durationSeconds: duration)
        case "cooldown_ended":
            return .ended
        default:
            return nil
        }
    }
}
