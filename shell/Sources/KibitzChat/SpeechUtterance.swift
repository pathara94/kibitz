/// Seam (ticket #9, TTS playback): deciding what text to speak aloud from
/// the same decided `ChatBubbleMessage` that `ChatBubbleState.apply` hands
/// to the chat-bubble display. Speaking exactly the displayed text is
/// trivial logic, but naming it as its own seam -- rather than inlining
/// `message.text` separately at the display call site and the speech call
/// site in `kibitz-glance-loop/main.swift` -- is what makes "the spoken
/// audio and the chat-bubble text match" (per the ticket's acceptance
/// criteria) an assertion about one shared source, not just a reading of
/// two call sites that happen to agree today. Pure: no `AVSpeechSynthesizer`
/// here at all; see `kibitz-glance-loop/main.swift`'s `Speaker` for the
/// thin, untested glue that actually plays audio, consistent with this
/// project's precedent of keeping real UI/OS glue thin and testing the pure
/// decision it's driven by.
public enum SpeechUtteranceContent {
    /// Returns the text that should be spoken for `message` -- exactly the
    /// text shown in the chat bubble, per the ticket's "spoken audio and
    /// chat-bubble text match" acceptance criterion.
    public static func decide(from message: ChatBubbleMessage) -> String {
        message.text
    }
}
