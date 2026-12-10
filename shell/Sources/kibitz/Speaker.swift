import AVFoundation
import KibitzChat
import KibitzVoice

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
/// Ticket #23 (live-mic self-echo): marks `speakingActivity` as speaking
/// for the duration of each utterance, so `VoiceSession` can discard a
/// live-mic transcript that is (or trails) kibitz's own TTS instead of
/// sending it to the Brain as a `user_reply`. `currentUtterance`'s identity
/// check in `handleUtteranceEnded` guards against a stale `didCancel` for
/// an utterance `stopSpeaking` just interrupted arriving after a newer
/// utterance has already started -- without it, that stale callback could
/// clear `speakingActivity` while the new utterance is still playing.
///
/// Thin, untested OS/hardware glue, consistent with kibitz-v0-spec.md's
/// Shell seam ("Real ... TTS/STT playback are treated as thin, untested OS
/// glue"); the actual suppression decision lives in the tested, pure
/// `SpeechSuppressionGate` (`KibitzVoice`), via `SpeakingActivity`.
@MainActor
final class Speaker: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private let speakingActivity: SpeakingActivity
    private var currentUtterance: AVSpeechUtterance?

    init(speakingActivity: SpeakingActivity) {
        self.speakingActivity = speakingActivity
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks `message`'s text aloud, interrupting any utterance already in
    /// progress so speech never overlaps or falls behind the chat bubble.
    func speak(_ message: ChatBubbleMessage) {
        let text = SpeechUtteranceContent.decide(from: message)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: nil) // system default voice, per v0 scope
        currentUtterance = utterance
        // Flagged before `speak(_:)` is even called, not on a later "did
        // start" callback -- there must be no window where audio could
        // already be playing without `speakingActivity` reflecting it.
        speakingActivity.speechStarted()
        synthesizer.speak(utterance)
    }

    private func handleUtteranceEnded(_ utterance: AVSpeechUtterance) {
        // Ignore a stale callback for an utterance `stopSpeaking`
        // already superseded -- see the type doc comment above.
        guard utterance === currentUtterance else { return }
        speakingActivity.speechEnded()
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in handleUtteranceEnded(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in handleUtteranceEnded(utterance) }
    }
}
