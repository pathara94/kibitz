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
/// renders text-only, never spoken). Any other message type is ignored,
/// per ticket #8's scope (a future type, e.g. `provider_status`, may get
/// its own handling later).
final class ReplyListener {
    private let connection: NDJSONConnection
    private let chatState: ChatBubbleState
    private let panel: ChatBubblePanel
    private let speaker: Speaker

    init(connection: NDJSONConnection, chatState: ChatBubbleState, panel: ChatBubblePanel, speaker: Speaker) {
        self.connection = connection
        self.chatState = chatState
        self.panel = panel
        self.speaker = speaker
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
            guard let decided = chatState.apply(message) else {
                continue
            }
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
        }
    }
}
