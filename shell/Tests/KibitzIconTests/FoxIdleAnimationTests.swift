import XCTest

@testable import KibitzIcon

/// Ticket #22: the pure time -> pose mapping for the fox's continuous
/// idle loop (blink + tail-wag + breathing bob, all running at once).
/// Deterministic given an explicit `time: TimeInterval`, so this is
/// testable without a real `Timer` -- `FloatingIconController`
/// (Sources/kibitz) is the untested glue that feeds it wall-clock time
/// on a repeating `Timer` and assigns the result to the button's image.
final class FoxIdleAnimationTests: XCTestCase {
    func testEyesStartOpenAndBrieflyCloseThenReopen() {
        let atRest = FoxIdleAnimation.pose(at: 0)
        let midBlink = FoxIdleAnimation.pose(at: FoxIdleAnimation.blinkDuration / 2)
        let afterBlink = FoxIdleAnimation.pose(at: FoxIdleAnimation.blinkDuration * 2)

        XCTAssertEqual(atRest.blink, 0, accuracy: 0.01)
        XCTAssertGreaterThan(midBlink.blink, 0.9)
        XCTAssertEqual(afterBlink.blink, 0, accuracy: 0.01)
    }

    func testBlinkingRecursPeriodically() {
        let firstCycle = FoxIdleAnimation.pose(at: FoxIdleAnimation.blinkDuration / 2)
        let secondCycle = FoxIdleAnimation.pose(at: FoxIdleAnimation.blinkPeriod + FoxIdleAnimation.blinkDuration / 2)

        XCTAssertGreaterThan(firstCycle.blink, 0.9)
        XCTAssertGreaterThan(secondCycle.blink, 0.9)
    }

    func testTailWagAndBobStayWithinBoundsAcrossManySamples() {
        for i in 0..<200 {
            let pose = FoxIdleAnimation.pose(at: TimeInterval(i) * 0.137)
            XCTAssertLessThanOrEqual(abs(pose.tailWag), 1.0001)
            XCTAssertLessThanOrEqual(abs(pose.bob), 1.0001)
        }
    }

    func testIdlePoseNeverTouchesTheReactionOnlyFields() {
        let pose = FoxIdleAnimation.pose(at: 1.23)

        XCTAssertEqual(pose.earDroop, 0)
        XCTAssertEqual(pose.bounce, 0)
        XCTAssertEqual(pose.headTilt, 0)
    }
}
