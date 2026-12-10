import XCTest

@testable import KibitzIcon

/// Ticket #22: the fox mascot's pure geometry seam, analogous to
/// `ChatBubbleGeometry.shape` (KibitzChat) for the chat bubble. Covers
/// only the generated `CGRect`/`CGPoint` output as a function of a
/// requested size and `FoxPose` -- the actual `NSBezierPath` fill is
/// untested AppKit glue (`FoxIconRenderer`, Sources/kibitz).
final class FoxGeometryTests: XCTestCase {
    func testTheHeadIsCenteredAndFitsWithinTheRequestedSizeAtRest() {
        let size = CGSize(width: 44, height: 44)

        let shape = FoxGeometry.shape(for: size, pose: .neutral)

        let bounds = CGRect(origin: .zero, size: size)
        XCTAssertTrue(bounds.contains(shape.headRect))
        XCTAssertEqual(shape.headRect.midX, bounds.midX, accuracy: 0.01)
    }

    func testTheHeadScalesLinearlyWithTheRequestedSize() {
        let small = FoxGeometry.shape(for: CGSize(width: 44, height: 44), pose: .neutral)
        let large = FoxGeometry.shape(for: CGSize(width: 88, height: 88), pose: .neutral)

        XCTAssertEqual(large.headRect.width, small.headRect.width * 2, accuracy: 0.01)
        XCTAssertEqual(large.headRect.height, small.headRect.height * 2, accuracy: 0.01)
    }

    func testBlinkingShrinksEyeHeightTowardButNotToZero() {
        let size = CGSize(width: 44, height: 44)
        var open = FoxPose.neutral
        open.blink = 0
        var closed = FoxPose.neutral
        closed.blink = 1

        let openShape = FoxGeometry.shape(for: size, pose: open)
        let closedShape = FoxGeometry.shape(for: size, pose: closed)

        XCTAssertLessThan(closedShape.leftEye.height, openShape.leftEye.height)
        XCTAssertGreaterThan(closedShape.leftEye.height, 0)
        XCTAssertLessThan(closedShape.rightEye.height, openShape.rightEye.height)
    }

    func testEarDroopLowersAndDriftsTheEarTipOutward() {
        let size = CGSize(width: 44, height: 44)
        var alert = FoxPose.neutral
        alert.earDroop = 0
        var drooped = FoxPose.neutral
        drooped.earDroop = 1

        let alertShape = FoxGeometry.shape(for: size, pose: alert)
        let droopedShape = FoxGeometry.shape(for: size, pose: drooped)

        // The left ear droops down and further left (outward, away from
        // the head's midline); the right ear is the mirror image.
        XCTAssertLessThan(droopedShape.leftEar.tip.y, alertShape.leftEar.tip.y)
        XCTAssertLessThan(droopedShape.leftEar.tip.x, alertShape.leftEar.tip.x)
        XCTAssertLessThan(droopedShape.rightEar.tip.y, alertShape.rightEar.tip.y)
        XCTAssertGreaterThan(droopedShape.rightEar.tip.x, alertShape.rightEar.tip.x)
    }

    func testTailWagSwingsTheTipInOppositeDirectionsAroundZero() {
        let size = CGSize(width: 44, height: 44)
        var left = FoxPose.neutral
        left.tailWag = -1
        var right = FoxPose.neutral
        right.tailWag = 1
        let centered = FoxGeometry.shape(for: size, pose: .neutral)

        let leftShape = FoxGeometry.shape(for: size, pose: left)
        let rightShape = FoxGeometry.shape(for: size, pose: right)

        XCTAssertLessThan(leftShape.tailTip.y, centered.tailTip.y)
        XCTAssertGreaterThan(rightShape.tailTip.y, centered.tailTip.y)
    }

    func testBounceLiftsTheHeadUpward() {
        let size = CGSize(width: 44, height: 44)
        var bounced = FoxPose.neutral
        bounced.bounce = 1

        let restShape = FoxGeometry.shape(for: size, pose: .neutral)
        let bouncedShape = FoxGeometry.shape(for: size, pose: bounced)

        XCTAssertGreaterThan(bouncedShape.headRect.minY, restShape.headRect.minY)
    }
}
