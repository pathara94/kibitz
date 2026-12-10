import Foundation

/// Thin, untested real-clock/thread-safety glue around the pure
/// `SpeechSuppressionGate` (ticket #23) -- shared between the real
/// `Speaker` (which calls `speechStarted`/`speechEnded`) and the real
/// `VoiceSession` (which calls `shouldSuppressTranscript`), running on
/// different threads (`Speaker` on the main actor; `VoiceSession`'s
/// recognition callback on whatever queue `SFSpeechRecognizer` happens to
/// use). Consistent with this project's precedent of keeping the real
/// clock/concurrency glue thin and separate from the tested pure decision
/// (`MicActivationController`'s `NSLock`-guarded `mode` is the same
/// pattern, for the same "written from one thread, read from another"
/// reason).
///
/// Uses `ProcessInfo.processInfo.systemUptime` (monotonic, seconds since
/// boot) rather than `Date()`, matching `FnKeyEventTap`'s `CGEvent`
/// timestamps -- a wall-clock jump (e.g. an NTP sync) must never cause a
/// spurious suppression-window miscalculation.
public final class SpeakingActivity {
    private let lock = NSLock()
    private var gate: SpeechSuppressionGate

    public init(trailingGrace: TimeInterval = 0.5) {
        self.gate = SpeechSuppressionGate(trailingGrace: trailingGrace)
    }

    /// Call right before handing a new utterance to the real
    /// `AVSpeechSynthesizer` -- see `SpeechSuppressionGate.speechStarted`.
    public func speechStarted() {
        lock.lock()
        defer { lock.unlock() }
        gate.speechStarted()
    }

    /// Call when that utterance finishes or is cancelled.
    public func speechEnded() {
        lock.lock()
        defer { lock.unlock() }
        gate.speechEnded(at: ProcessInfo.processInfo.systemUptime)
    }

    /// Whether a transcript arriving right now should be suppressed.
    public func shouldSuppressTranscript() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return gate.shouldSuppressTranscript(arrivingAt: ProcessInfo.processInfo.systemUptime)
    }
}
