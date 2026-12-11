import Foundation
import KibitzChat
import KibitzIPC

/// Runs a blocking `connection.receive()` loop on a dedicated background
/// thread -- the only thread that ever calls `.receive()` on this
/// connection -- and on a `speak` message, updates `ChatBubbleState` and
/// (back on the main actor) the real `ChatBubblePanel`, always, and the
/// real `Speaker`, only for `advice`/`question` (ticket #26: `acknowledgement`
/// -- including a glance-triggered one, and the fixed provider-error
/// fallback text `JudgeLoop.on_voice_query` sends under that same outcome --
/// renders text-only, never spoken). On an `ambient_check_in` message
/// (ticket #19), updates the panel's dimmer filler tier instead -- never
/// `Speaker`, and never `ChatBubbleState` either, since it's not a real
/// judged outcome (Cooldown-suppression for this one is entirely Brain-
/// side already: the automatic path only ever sends it when Cooldown
/// isn't active, and the on-demand path deliberately ignores Cooldown
/// the same way a deliberate reply does). On a `cooldown_started`/
/// `cooldown_ended` message (ticket #28), forwards it to `onCooldownStatus`
/// -- never touches the chat bubble or `Speaker` at all, since these only
/// drive the floating icon's countdown label. Any other message type is
/// ignored, per ticket #8's scope (a future type, e.g. `provider_status`,
/// may get its own handling later).
final class ReplyListener {
    private let connection: NDJSONConnection
    private let chatState: ChatBubbleState
    private let panel: ChatBubblePanel
    private let speaker: Speaker
    private let onCooldownStatus: (CooldownStatusMessage) -> Void

    init(
        connection: NDJSONConnection,
        chatState: ChatBubbleState,
        panel: ChatBubblePanel,
        speaker: Speaker,
        onCooldownStatus: @escaping (CooldownStatusMessage) -> Void
    ) {
        self.connection = connection
        self.chatState = chatState
        self.panel = panel
        self.speaker = speaker
        self.onCooldownStatus = onCooldownStatus
    }

    func start() {
        let thread = Thread { [weak self] in
            self?.runLoop()
        }
        thread.name = "kibitz.reply-listener"
        thread.start()
    }

    private func runLoop() {
        while true {
            let message: [String: Any]
            do {
                message = try connection.receive()
            } catch {
                print("kibitz: Brain connection closed: \(error)")
                return
            }
            // `apply` itself decides whether `message` is a well-formed
            // `speak` message; a `nil` result means "ignored, nothing to
            // show" (not a `speak` message, or a malformed one) -- there's
            // no need to call `ChatBubbleContent.decide` separately here.
            if let decided = chatState.apply(message) {
                let panel = self.panel
                let speaker = self.speaker
                Task { @MainActor in
                    panel.show(decided)
                    // Ticket #26: only a real substantive outcome is spoken --
                    // `acknowledgement` (ambient or reply-sourced, including
                    // the fixed error-fallback text) is shown but never voiced.
                    if decided.outcome == "advice" || decided.outcome == "question" {
                        speaker.speak(decided)
                    }
                }
                continue
            }
            // Ticket #19: not a `speak` message -- check for the separate
            // `ambient_check_in` type. `chatState` is deliberately not
            // involved at all here (see this type's doc comment above).
            if let ambientMessage = AmbientCheckInContent.decide(from: message) {
                let panel = self.panel
                Task { @MainActor in
                    panel.showAmbientCheckIn(ambientMessage)
                }
                continue
            }
            // Ticket #28: `cooldown_started`/`cooldown_ended` -- drives
            // the floating icon's countdown label only, never the chat
            // bubble/Speaker.
            if let cooldownStatus = CooldownStatusContent.decide(from: message) {
                let onCooldownStatus = self.onCooldownStatus
                Task { @MainActor in
                    onCooldownStatus(cooldownStatus)
                }
            }
        }
    }
}
