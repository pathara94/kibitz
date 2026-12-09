import XCTest

@testable import KibitzChat

/// Ticket #15: the pure geometry seam for the chat bubble's cloud/speech-
/// bubble outline. Tests here cover only `ChatBubbleGeometry.shape`'s
/// pure CoreGraphics output (body rect + tail points); the real
/// `NSBezierPath`/`NSView` rendering built from that output is untested
/// AppKit glue, consistent with this project's precedent (see
/// `ChatBubblePanel`'s doc comments).
final class ChatBubbleShapeTests: XCTestCase {
    func testTheBodyAndTailTogetherExactlyFillTheRequestedSize() {
        let size = CGSize(width: 320, height: 90)

        let shape = ChatBubbleGeometry.shape(for: size, tailCorner: .bottomRight)

        let tailBoundingBox = CGRect(
            x: min(shape.tailBaseLeft.x, shape.tailBaseRight.x, shape.tailTip.x),
            y: min(shape.tailBaseLeft.y, shape.tailBaseRight.y, shape.tailTip.y),
            width: max(shape.tailBaseLeft.x, shape.tailBaseRight.x, shape.tailTip.x)
                - min(shape.tailBaseLeft.x, shape.tailBaseRight.x, shape.tailTip.x),
            height: max(shape.tailBaseLeft.y, shape.tailBaseRight.y, shape.tailTip.y)
                - min(shape.tailBaseLeft.y, shape.tailBaseRight.y, shape.tailTip.y)
        )
        let combined = shape.bodyRect.union(tailBoundingBox)

        XCTAssertEqual(combined, CGRect(origin: .zero, size: size))
    }

    func testTheTailPointsTowardTheRequestedCorner() {
        let size = CGSize(width: 320, height: 90)

        let rightTail = ChatBubbleGeometry.shape(for: size, tailCorner: .bottomRight)
        let leftTail = ChatBubbleGeometry.shape(for: size, tailCorner: .bottomLeft)

        // A right-pointing tail's tip sits right of the body's midline
        // and right of its own base; a left-pointing tail mirrors that.
        XCTAssertGreaterThan(rightTail.tailTip.x, rightTail.bodyRect.midX)
        XCTAssertGreaterThan(rightTail.tailTip.x, rightTail.tailBaseRight.x)

        XCTAssertLessThan(leftTail.tailTip.x, leftTail.bodyRect.midX)
        XCTAssertLessThan(leftTail.tailTip.x, leftTail.tailBaseLeft.x)
    }
}
