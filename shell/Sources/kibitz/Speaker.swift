import AVFoundation
import KibitzChat

/// Reads a decided `ChatBubbleMessage` aloud via the native macOS TTS voice
/// (ticket #9). The text spoken is whatever `SpeechUtteranceContent.decide`
/// returns for the same decided message `ChatBubblePanel.show` is given --
/// display and speech both derive from one shared source.
///
/// `stopSpeaking(at: .immediate)` before every new utterance mirrors
/// `ChatBubbleState.apply`'s "replace, never queue" display semantics, so a
/// rapid run of outcomes never leaves speech lagging behind a
/// since-replaced chat bubble, nor overlapping/garbling two utterances.
///
/// Thin, untested OS/hardware glue, consistent with kibitz-v0-spec.md's
/// Shell seam ("Real ... TTS/STT playback are treated as thin, untested OS
/// glue").
@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    /// Speaks `message`'s text aloud, interrupting any utterance already in
    /// progress so speech never overlaps or falls behind the chat bubble.
    func speak(_ message: ChatBubbleMessage) {
        let text = SpeechUtteranceContent.decide(from: message)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: nil) // system default voice, per v0 scope
        synthesizer.speak(utterance)
    }
}
