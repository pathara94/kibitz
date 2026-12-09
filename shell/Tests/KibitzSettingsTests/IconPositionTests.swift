import CoreGraphics
import XCTest
@testable import KibitzSettings

/// Ticket #14 seam: `IconPosition.clamped(to:iconSize:)` is the pure
/// geometry behind "clamp the loaded/restored position to the current
/// screen on launch" -- it doesn't touch `NSScreen` itself, so it's
/// exercised here against plain `CGRect`/`CGSize` values standing in for
/// `NSScreen.main?.visibleFrame`.
final class IconPositionTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let iconSize = CGSize(width: 44, height: 44)

    func testPositionAlreadyWellInsideTheScreenIsUnchanged() {
        let position = IconPosition(x: 500, y: 400)

        let clamped = position.clamped(to: screen, iconSize: iconSize)

        XCTAssertEqual(clamped, position)
    }

    func testPositionLeftOfTheScreenIsPulledToTheLeftEdge() {
        let position = IconPosition(x: -200, y: 400)

        let clamped = position.clamped(to: screen, iconSize: iconSize)

        XCTAssertEqual(clamped.x, screen.minX)
        XCTAssertEqual(clamped.y, 400)
    }

    /// The right/top edges must account for the icon's own size, not just
    /// its origin corner -- otherwise an icon "clamped" to the far edge
    /// would still hang half off-screen.
    func testPositionRightOfTheScreenIsPulledInByTheIconWidth() {
        let position = IconPosition(x: 5000, y: 400)

        let clamped = position.clamped(to: screen, iconSize: iconSize)

        XCTAssertEqual(clamped.x, screen.maxX - iconSize.width)
    }

    func testPositionBelowTheScreenIsPulledToTheBottomEdge() {
        let position = IconPosition(x: 500, y: -900)

        let clamped = position.clamped(to: screen, iconSize: iconSize)

        XCTAssertEqual(clamped.y, screen.minY)
    }

    func testPositionAboveTheScreenIsPulledInByTheIconHeight() {
        let position = IconPosition(x: 500, y: 9000)

        let clamped = position.clamped(to: screen, iconSize: iconSize)

        XCTAssertEqual(clamped.y, screen.maxY - iconSize.height)
    }

    /// A degenerate screen smaller than the icon itself must not trap
    /// (e.g. via `ClosedRange.clamped(to:)` on an inverted range) --
    /// pinning to the near edge is an acceptable fallback.
    func testScreenSmallerThanTheIconDoesNotTrap() {
        let tinyScreen = CGRect(x: 0, y: 0, width: 10, height: 10)
        let position = IconPosition(x: 500, y: 500)

        let clamped = position.clamped(to: tinyScreen, iconSize: iconSize)

        XCTAssertEqual(clamped.x, tinyScreen.minX)
        XCTAssertEqual(clamped.y, tinyScreen.minY)
    }
}
