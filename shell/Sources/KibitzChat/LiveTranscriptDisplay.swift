/// Ticket #24: formats the live, in-progress voice transcript shown in the
/// chat bubble while `VoiceSession` is actively listening. Needs its own
/// clearly-labeled prefix rather than showing the bare transcript
/// unlabeled, which could otherwise read as kibitz's own words -- exactly
/// backwards from what it actually is (what *you're* saying, not what
/// kibitz is telling you). Pure string formatting only; the real
/// rendering (italic font, panel display) is thin AppKit glue in
/// `shell/Sources/kibitz/ChatBubblePanel.swift`.
public enum LiveTranscriptDisplay {
    public static func text(for transcript: String) -> String {
        "You: \(transcript)"
    }
}
