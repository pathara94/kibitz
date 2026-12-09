import XCTest
@testable import KibitzVoice

/// Ticket #13 seam 2: the pure hold-vs-release decision logic for
/// long-press Fn activation, independent of any real `Timer`/`CGEventTap`
/// -- same precedent as `DoubleTapDetectorTests`. `keyDown(at:)` returns
/// the arm-deadline the Timer-glue should schedule against; `deadlineReached()`
/// is what that glue calls when its `Timer` actually fires, and decides
/// whether to really start listening now (the key might already have been
/// released); `keyUp(at:)` decides whether an active long-press should stop.
final class LongPressDetectorTests: XCTestCase {
    func testKeyUpBeforeTheThresholdMeansNothingStartedAndNothingToStop() {
        var detector = LongPressDetector(threshold: 0.5)

        let deadline = detector.keyDown(at: 10.0)
        XCTAssertEqual(deadline, 10.5)

        // Released well before the deadline -- no long-press ever started.
        let shouldStop = detector.keyUp(at: 10.2)
        XCTAssertFalse(shouldStop)
    }

    func testDeadlineReachedWhileStillHeldDownStartsListening() {
        var detector = LongPressDetector(threshold: 0.5)

        _ = detector.keyDown(at: 10.0)
        let shouldStart = detector.deadlineReached()

        XCTAssertTrue(shouldStart)
    }

    func testDeadlineReachedAfterAnEarlyKeyUpDoesNotStartListening() {
        var detector = LongPressDetector(threshold: 0.5)

        _ = detector.keyDown(at: 10.0)
        _ = detector.keyUp(at: 10.2) // released before the Timer fired

        // The scheduled Timer still fires at the old deadline (it isn't
        // cancellable from inside this pure detector) -- deadlineReached()
        // must say "no" since the key was already released.
        let shouldStart = detector.deadlineReached()

        XCTAssertFalse(shouldStart)
    }

    func testKeyUpAfterAStartedLongPressStopsIt() {
        var detector = LongPressDetector(threshold: 0.5)

        _ = detector.keyDown(at: 10.0)
        XCTAssertTrue(detector.deadlineReached()) // long-press starts

        let shouldStop = detector.keyUp(at: 11.0)

        XCTAssertTrue(shouldStop)
    }

    func testANewKeyDownAfterAFullCycleCanStartAnotherLongPress() {
        var detector = LongPressDetector(threshold: 0.5)

        _ = detector.keyDown(at: 10.0)
        XCTAssertTrue(detector.deadlineReached())
        XCTAssertTrue(detector.keyUp(at: 11.0))

        let secondDeadline = detector.keyDown(at: 20.0)
        XCTAssertEqual(secondDeadline, 20.5)
        XCTAssertTrue(detector.deadlineReached())
    }
}
