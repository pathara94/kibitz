import CoreGraphics
import XCTest
@testable import KibitzSettings

/// Ticket #14 seam: `DragGestureClassifier.hasExceededThreshold` is the one
/// pure piece of the floating icon's click-vs-drag gesture --
/// `DraggableIconButton`'s actual `mouseDown`/`mouseDragged`/`mouseUp`
/// overrides are real AppKit mouse-event glue and aren't unit-tested here,
/// consistent with this project's `*WindowController`/`*Panel` precedent.
final class DragGestureClassifierTests: XCTestCase {
    func testNoMovementAtAllIsNotADrag() {
        let start = CGPoint(x: 100, y: 100)

        XCTAssertFalse(DragGestureClassifier.hasExceededThreshold(from: start, to: start))
    }

    func testTinyJitterBelowTheThresholdIsNotADrag() {
        let start = CGPoint(x: 100, y: 100)
        let current = CGPoint(x: 101, y: 100) // 1pt, well under the threshold

        XCTAssertFalse(DragGestureClassifier.hasExceededThreshold(from: start, to: current))
    }

    func testMovementPastTheThresholdIsADrag() {
        let start = CGPoint(x: 100, y: 100)
        let current = CGPoint(x: 120, y: 100) // 20pt, well past the threshold

        XCTAssertTrue(DragGestureClassifier.hasExceededThreshold(from: start, to: current))
    }

    /// The threshold applies to the diagonal distance, not either axis in
    /// isolation -- movement split across both x and y should still count
    /// toward it.
    func testDiagonalMovementPastTheThresholdIsADrag() {
        let start = CGPoint(x: 0, y: 0)
        let current = CGPoint(x: 3, y: 3) // distance ~4.24, past a threshold of 4

        XCTAssertTrue(DragGestureClassifier.hasExceededThreshold(from: start, to: current))
    }
}
