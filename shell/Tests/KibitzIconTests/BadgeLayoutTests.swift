import XCTest

@testable import KibitzIcon

/// Ticket #22: pure placement for the floating icon's secondary allowed/
/// blocked badge (the existing checkmark-shield/xmark-shield imagery,
/// reused as-is -- see `FoxIconRenderer`, Sources/kibitz, for where it's
/// actually drawn). Tests here only cover the badge's size/position math;
/// which image is drawn into that rect is untested AppKit glue.
final class BadgeLayoutTests: XCTestCase {
    func testTheBadgeIsVisiblySmallerThanTheIcon() {
        let iconSize = CGSize(width: 44, height: 44)

        let badge = BadgeLayout.frame(forIconSize: iconSize)

        XCTAssertLessThan(badge.width, iconSize.width * 0.6)
        XCTAssertLessThan(badge.height, iconSize.height * 0.6)
    }

    func testTheBadgeFitsEntirelyWithinTheIconBounds() {
        let iconSize = CGSize(width: 44, height: 44)
        let iconBounds = CGRect(origin: .zero, size: iconSize)

        let badge = BadgeLayout.frame(forIconSize: iconSize)

        XCTAssertTrue(iconBounds.contains(badge))
    }

    func testTheBadgeScalesProportionallyWithTheIconSize() {
        let small = BadgeLayout.frame(forIconSize: CGSize(width: 44, height: 44))
        let large = BadgeLayout.frame(forIconSize: CGSize(width: 88, height: 88))

        XCTAssertEqual(large.width, small.width * 2, accuracy: 0.001)
        XCTAssertEqual(large.height, small.height * 2, accuracy: 0.001)
    }
}
