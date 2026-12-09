import XCTest
@testable import KibitzSettings

final class ChangeDetectorTests: XCTestCase {
    func testTheFirstPollAlwaysReportsAChangeToEstablishABaseline() {
        let detector = ChangeDetector<Double>()

        XCTAssertTrue(detector.hasChanged(to: 600.0))
    }

    func testNoChangeIsReportedOnceTheSameValueIsCommitted() {
        var detector = ChangeDetector<Double>()
        detector.commit(600.0)

        XCTAssertFalse(detector.hasChanged(to: 600.0))
    }

    func testADifferentValueIsReportedAsChangedAfterACommit() {
        var detector = ChangeDetector<Double>()
        detector.commit(600.0)

        XCTAssertTrue(detector.hasChanged(to: 5.0))
    }

    func testAFailedActionThatNeverCommitsKeepsReportingAChangeOnEveryPoll() {
        // Models a caller whose action (e.g. a network send) fails and so
        // deliberately never calls `commit` -- the next poll should still
        // see a pending change, not silently give up on it.
        let detector = ChangeDetector<Double>()

        XCTAssertTrue(detector.hasChanged(to: 5.0))
        XCTAssertTrue(detector.hasChanged(to: 5.0)) // still uncommitted
    }
}
