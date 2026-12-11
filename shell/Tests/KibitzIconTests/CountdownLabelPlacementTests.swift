import CoreGraphics
import XCTest

@testable import KibitzIcon

final class CountdownLabelPlacementTests: XCTestCase {
    private let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let labelSize = CGSize(width: 100, height: 20)

    func testSitsToTheLeftOfTheIconVerticallyCenteredOnItWhenThereIsRoom() {
        let iconFrame = CGRect(x: 700, y: 400, width: 44, height: 44)

        let origin = CountdownLabelPlacement.origin(iconFrame: iconFrame, labelSize: labelSize, screenFrame: screenFrame)

        XCTAssertEqual(origin.x, iconFrame.minX - CountdownLabelPlacement.defaultGap - labelSize.width)
        XCTAssertEqual(origin.y, iconFrame.midY - labelSize.height / 2)
    }

    func testFallsBackToTheIconsRightWhenDraggedToTheLeftEdge() {
        let iconFrame = CGRect(x: 0, y: 400, width: 44, height: 44)

        let origin = CountdownLabelPlacement.origin(iconFrame: iconFrame, labelSize: labelSize, screenFrame: screenFrame)

        XCTAssertEqual(origin.x, iconFrame.maxX + CountdownLabelPlacement.defaultGap)
    }

    func testClampsOnScreenWhenEvenTheRightFallbackWouldOverflow() {
        // No room to the left (icon at the very left edge) *and* a label
        // wide enough that naively placing it just right of the icon
        // would still run off the screen's right edge.
        let iconFrame = CGRect(x: 0, y: 400, width: 44, height: 44)
        let wideLabel = CGSize(width: 1400, height: 20)

        let origin = CountdownLabelPlacement.origin(iconFrame: iconFrame, labelSize: wideLabel, screenFrame: screenFrame)

        XCTAssertLessThanOrEqual(origin.x + wideLabel.width, screenFrame.maxX)
    }

    func testALabelWiderThanTheScreenFallsBackToTheScreensMinXRatherThanCrashing() {
        let iconFrame = CGRect(x: 0, y: 400, width: 44, height: 44)
        let hugeLabel = CGSize(width: screenFrame.width + 100, height: 20)

        let origin = CountdownLabelPlacement.origin(iconFrame: iconFrame, labelSize: hugeLabel, screenFrame: screenFrame)

        XCTAssertEqual(origin.x, screenFrame.minX)
    }
}
