import CoreGraphics
import XCTest

@testable import KibitzChat

/// Ticket #21's seam: computing where the bubble should sit and which way
/// its tail should point, given the floating icon's current (now
/// draggable, #14) frame -- not the pure `ChatBubbleGeometry.shape`
/// (unaffected here), but the anchoring decision layered on top of it.
final class ChatBubbleAnchoringTests: XCTestCase {
    private let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let bubbleSize = CGSize(width: 320, height: 90)

    func testAnIconInItsOldDefaultBottomRightCornerPlacesTheBubbleAboveItWithARightLeaningTail() {
        // Mirrors FloatingIconController's real historical default
        // placement (bottom-right corner, 24pt inset, 44x44).
        let iconFrame = CGRect(x: 1372, y: 24, width: 44, height: 44)

        let anchor = ChatBubbleAnchoring.anchor(iconFrame: iconFrame, bubbleSize: bubbleSize, screenFrame: screenFrame)

        XCTAssertEqual(anchor.tailEdge, .bottom) // plenty of room above the icon
        XCTAssertEqual(anchor.tailCorner, .bottomRight) // icon sits to the bubble's right
        XCTAssertEqual(anchor.origin.y, iconFrame.maxY + ChatBubbleAnchoring.defaultGap)
    }

    func testAnIconDraggedNearTheTopOfTheScreenPlacesTheBubbleBelowItWithAnUpwardTail() {
        let iconFrame = CGRect(x: 700, y: 860, width: 44, height: 44)

        let anchor = ChatBubbleAnchoring.anchor(iconFrame: iconFrame, bubbleSize: bubbleSize, screenFrame: screenFrame)

        // No room to fit a 90pt-tall bubble above a 44pt icon sitting at
        // y=860 on a 900pt-tall screen -- must fall back to below.
        XCTAssertEqual(anchor.tailEdge, .top)
        XCTAssertLessThan(anchor.origin.y, iconFrame.minY)
    }

    func testAnIconDraggedToTheLeftEdgeClampsTheBubbleOnScreenWithALeftLeaningTailTowardTheIcon() {
        let iconFrame = CGRect(x: 0, y: 400, width: 44, height: 44)

        let anchor = ChatBubbleAnchoring.anchor(iconFrame: iconFrame, bubbleSize: bubbleSize, screenFrame: screenFrame)

        XCTAssertEqual(anchor.origin.x, 0) // clamped to stay on screen, can't center over the icon
        // The icon ends up to the *left* of the clamped bubble -- the
        // tail must lean left to still visually point at it, even though
        // centering alone would have suggested the opposite.
        XCTAssertEqual(anchor.tailCorner, .bottomLeft)
    }

    func testAnIconDraggedToTheRightEdgeClampsTheBubbleOnScreenWithARightLeaningTailTowardTheIcon() {
        let iconFrame = CGRect(x: 1396, y: 400, width: 44, height: 44)

        let anchor = ChatBubbleAnchoring.anchor(iconFrame: iconFrame, bubbleSize: bubbleSize, screenFrame: screenFrame)

        XCTAssertEqual(anchor.origin.x, screenFrame.maxX - bubbleSize.width)
        XCTAssertEqual(anchor.tailCorner, .bottomRight)
    }

    func testABubbleWiderThanTheScreenFallsBackToTheScreensMinXRatherThanCrashing() {
        let iconFrame = CGRect(x: 700, y: 400, width: 44, height: 44)
        let hugeBubble = CGSize(width: screenFrame.width + 100, height: 90)

        let anchor = ChatBubbleAnchoring.anchor(iconFrame: iconFrame, bubbleSize: hugeBubble, screenFrame: screenFrame)

        XCTAssertEqual(anchor.origin.x, screenFrame.minX)
    }
}
