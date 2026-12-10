import XCTest
@testable import KibitzVoice

/// Ticket #23's pure decision seam: given when `Speaker` last started/ended
/// an utterance, should a live-mic transcript arriving right now be treated
/// as (possibly) kibitz's own TTS echo rather than genuine user speech?
/// Same precedent as `DoubleTapDetectorTests`/`LongPressDetectorTests`: a
/// pure state machine driven by synthetic timestamps, no real
/// `AVSpeechSynthesizer`/`SFSpeechRecognizer` involved.
final class SpeechSuppressionGateTests: XCTestCase {
    func testNoSpeechEverMeansNoSuppression() {
        let gate = SpeechSuppressionGate(trailingGrace: 0.5)

        XCTAssertFalse(gate.shouldSuppressTranscript(arrivingAt: 10.0))
    }

    func testTranscriptArrivingWhileSpeechStillInProgressIsSuppressed() {
        var gate = SpeechSuppressionGate(trailingGrace: 0.5)

        gate.speechStarted()

        // Still speaking (no `speechEnded` yet), even much later -- an
        // utterance with no end in sight must never leak through.
        XCTAssertTrue(gate.shouldSuppressTranscript(arrivingAt: 100.0))
    }

    func testTranscriptArrivingShortlyAfterSpeechEndedIsSuppressed() {
        var gate = SpeechSuppressionGate(trailingGrace: 0.5)

        gate.speechStarted()
        gate.speechEnded(at: 10.0)

        // Within the trailing-grace window -- likely the recognizer still
        // finalizing on kibitz's own trailing echo.
        XCTAssertTrue(gate.shouldSuppressTranscript(arrivingAt: 10.2))
    }

    func testTranscriptArrivingAfterTrailingGraceElapsedIsNotSuppressed() {
        var gate = SpeechSuppressionGate(trailingGrace: 0.5)

        gate.speechStarted()
        gate.speechEnded(at: 10.0)

        // A genuine, prompt reply arriving after the grace window must
        // still be captured -- the "don't over-suppress" acceptance
        // criterion.
        XCTAssertFalse(gate.shouldSuppressTranscript(arrivingAt: 10.6))
    }

    func testTranscriptArrivingExactlyAtTheGraceBoundaryIsNotSuppressed() {
        var gate = SpeechSuppressionGate(trailingGrace: 0.5)

        gate.speechStarted()
        gate.speechEnded(at: 10.0)

        XCTAssertFalse(gate.shouldSuppressTranscript(arrivingAt: 10.5))
    }

    func testSpeakingAgainBeforeGraceElapsesResumesSuppressionImmediately() {
        var gate = SpeechSuppressionGate(trailingGrace: 0.5)

        gate.speechStarted()
        gate.speechEnded(at: 10.0)
        gate.speechStarted() // kibitz starts a second utterance right away

        // Back in progress -- must suppress again regardless of the first
        // utterance's now-stale `speechEnded` timestamp.
        XCTAssertTrue(gate.shouldSuppressTranscript(arrivingAt: 10.1))
    }

    func testTranscriptArrivingBeforeSpeechEverStartedIsNotSuppressed() {
        let gate = SpeechSuppressionGate(trailingGrace: 0.5)

        XCTAssertFalse(gate.shouldSuppressTranscript(arrivingAt: 0.0))
    }
}
