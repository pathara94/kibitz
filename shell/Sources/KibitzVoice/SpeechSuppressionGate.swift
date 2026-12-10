import Foundation

/// Pure decision seam for ticket #23 (live-mic self-echo): given when
/// `Speaker` last started/ended speaking, should a transcript arriving
/// right now be treated as (possibly) kibitz's own TTS echo rather than
/// genuine user speech, and therefore discarded instead of sent as a
/// `user_reply`? Same precedent as `DoubleTapDetector`/`LongPressDetector`:
/// a pure state machine driven by caller-supplied timestamps, with no real
/// `AVSpeechSynthesizer`/`SFSpeechRecognizer` involved -- callers (the real
/// `Speaker`/`VoiceSession` glue) feed it real-clock timestamps in order.
public struct SpeechSuppressionGate {
    /// How long after `Speaker` stops speaking a transcript is still
    /// treated as suspect. Covers `SFSpeechRecognizer`'s own end-pointing
    /// (silence-detection) lag, so the trailing edge of kibitz's own echo
    /// doesn't slip through as a `user_reply` just because the final
    /// result happened to be delivered a moment after speech actually
    /// stopped. Deliberately short -- long enough to absorb that
    /// finalization lag, short enough that a genuine reply arriving
    /// "immediately after" kibitz finishes speaking (ticket #23's
    /// "don't over-suppress" acceptance criterion) is never discarded just
    /// for being prompt.
    public let trailingGrace: TimeInterval

    private var isSpeaking = false
    private var speakingEndedAt: TimeInterval?

    public init(trailingGrace: TimeInterval) {
        self.trailingGrace = trailingGrace
    }

    /// Call when `Speaker` commits to a new utterance (right before handing
    /// it to the real synthesizer, not waiting for a "did start" callback,
    /// so there's no window where speech is already audible but not yet
    /// flagged).
    public mutating func speechStarted() {
        isSpeaking = true
        speakingEndedAt = nil
    }

    /// Call when that utterance finishes or is cancelled, at `timestamp`.
    public mutating func speechEnded(at timestamp: TimeInterval) {
        isSpeaking = false
        speakingEndedAt = timestamp
    }

    /// Whether a transcript arriving at `timestamp` should be suppressed.
    public func shouldSuppressTranscript(arrivingAt timestamp: TimeInterval) -> Bool {
        if isSpeaking {
            return true
        }
        guard let speakingEndedAt else {
            return false
        }
        return timestamp - speakingEndedAt < trailingGrace
    }
}
