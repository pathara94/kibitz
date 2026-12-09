/// Seam 3 (ticket #8): deciding what the floating chat bubble should show
/// from an incoming Brain message, and — the ticket's "only one message is
/// shown at a time; no backlog of multiple outcomes piling up" acceptance
/// criterion — *replacing* whatever was being shown rather than queuing.
/// Pure: no NSPanel/UI code here at all; see kibitz-glance-loop/main.swift
/// for the thin, untested glue that renders `ChatBubbleState.currentMessage`
/// onto a real panel, consistent with this project's precedent of keeping
/// real UI/OS glue thin and testing the pure decision it's driven by.

/// What the chat bubble shows for one `speak` message: the Judge outcome
/// (per GLOSSARY.md's four-outcome taxonomy) plus the spoken text.
public struct ChatBubbleMessage: Equatable {
    public let outcome: String
    public let text: String

    public init(outcome: String, text: String) {
        self.outcome = outcome
        self.text = text
    }
}

/// Pure extraction: given one already-JSON-decoded Brain message, decides
/// whether it should become a `ChatBubbleMessage`.
public enum ChatBubbleContent {
    /// Returns a `ChatBubbleMessage` for a well-formed `speak` message
    /// (per docs/design/ipc-protocol.md: `{"type": "speak", "outcome":
    /// ..., "text": ...}`), or `nil` for anything else — a different
    /// message type (e.g. `pong`, a future `provider_status`) or a
    /// malformed `speak` message missing `outcome`/`text`. `nil` means
    /// "nothing to show," never "clear what's currently shown" — that
    /// distinction is `ChatBubbleState.apply`'s job, not this function's.
    public static func decide(from message: [String: Any]) -> ChatBubbleMessage? {
        guard message["type"] as? String == "speak",
              let outcome = message["outcome"] as? String,
              let text = message["text"] as? String
        else {
            return nil
        }
        return ChatBubbleMessage(outcome: outcome, text: text)
    }
}

/// Owns what the chat bubble currently shows. A `speak` message *replaces*
/// `currentMessage` outright rather than appending to any kind of queue —
/// there is no queue in this type at all, which is what guarantees the
/// ticket's "no backlog of multiple outcomes piling up" criterion: at most
/// one message can ever be current, by construction, independent of how
/// many `speak` messages arrive before anyone looks.
public final class ChatBubbleState {
    public private(set) var currentMessage: ChatBubbleMessage?

    public init() {}

    /// Applies one incoming Brain message. A decodable `speak` message
    /// replaces `currentMessage` and is returned; any other message type
    /// (or a malformed `speak` message) leaves the current display
    /// untouched and returns `nil` — `nil` means "this message didn't
    /// update anything," not "nothing is currently shown," so a caller
    /// (e.g. `kibitz-glance-loop`'s reply listener) can tell whether to
    /// re-render *without* calling `ChatBubbleContent.decide` a second
    /// time itself.
    @discardableResult
    public func apply(_ message: [String: Any]) -> ChatBubbleMessage? {
        guard let decided = ChatBubbleContent.decide(from: message) else {
            return nil
        }
        currentMessage = decided
        return decided
    }
}
