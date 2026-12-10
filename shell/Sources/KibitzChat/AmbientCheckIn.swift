/// Ticket #19's seam: deciding whether an incoming Brain message is an
/// `ambient_check_in` -- a brief, model-generated filler phrase, deliberately
/// a *separate* message type from `speak` (see `docs/design/ipc-protocol.md`)
/// rather than a fifth pseudo-outcome layered onto `ChatBubbleMessage`, so
/// the Shell can render it as its own, visually distinct, lighter tier
/// without touching `ChatBubbleContent`/`ChatBubbleState`'s already-tested
/// behavior at all. Pure: no NSPanel/UI code here -- see
/// `shell/Sources/kibitz/ChatBubblePanel.swift` for the thin, untested glue
/// that renders this onto a real panel.

/// What the chat bubble shows for one `ambient_check_in` message: just the
/// filler text -- there's no outcome field (per the wire protocol; this
/// message type never represents a real judged outcome).
public struct AmbientCheckInMessage: Equatable {
    public let text: String

    public init(text: String) {
        self.text = text
    }
}

/// Pure extraction: given one already-JSON-decoded Brain message, decides
/// whether it should become an `AmbientCheckInMessage`.
public enum AmbientCheckInContent {
    /// Returns an `AmbientCheckInMessage` for a well-formed `ambient_check_in`
    /// message (`{"type": "ambient_check_in", "text": ...}`), or `nil` for
    /// anything else -- a different message type (e.g. `speak`, `pong`) or
    /// a malformed one missing `text`.
    public static func decide(from message: [String: Any]) -> AmbientCheckInMessage? {
        guard message["type"] as? String == "ambient_check_in",
              let text = message["text"] as? String
        else {
            return nil
        }
        return AmbientCheckInMessage(text: text)
    }
}
