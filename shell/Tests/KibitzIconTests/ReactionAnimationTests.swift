import XCTest

@testable import KibitzIcon

/// Ticket #22: pure logic for which one-shot reaction animation plays on
/// an allowed/blocked transition, and the shape of each reaction's pose
/// curve over its own progress (`0...1`). `IconAnimationState` is what
/// actually sequences these against wall-clock time; this file only
/// covers the transition -> animation mapping and the per-progress pose.
final class ReactionAnimationTests: XCTestCase {
    func testBlockedToAllowedIsAPerkUpBounce() {
        XCTAssertEqual(ReactionTransition.reaction(from: .blocked, to: .allowed), .perkUp)
    }

    func testAllowedToBlockedIsAnEarDroop() {
        XCTAssertEqual(ReactionTransition.reaction(from: .allowed, to: .blocked), .earDroop)
    }

    func testNoReactionWhenTheCategoryDoesNotChange() {
        XCTAssertNil(ReactionTransition.reaction(from: .allowed, to: .allowed))
        XCTAssertNil(ReactionTransition.reaction(from: .blocked, to: .blocked))
    }

    func testPerkUpStartsAndEndsAtRestWithItsBounceInTheMiddle() {
        let start = ReactionAnimationCurve.pose(for: .perkUp, progress: 0)
        let middle = ReactionAnimationCurve.pose(for: .perkUp, progress: 0.5)
        let end = ReactionAnimationCurve.pose(for: .perkUp, progress: 1)

        XCTAssertEqual(start.bounce, 0, accuracy: 0.01)
        XCTAssertEqual(end.bounce, 0, accuracy: 0.01)
        XCTAssertGreaterThan(middle.bounce, 0.9)
    }

    func testEarDroopStartsAndEndsAtRestWithItsDroopInTheMiddle() {
        let start = ReactionAnimationCurve.pose(for: .earDroop, progress: 0)
        let middle = ReactionAnimationCurve.pose(for: .earDroop, progress: 0.5)
        let end = ReactionAnimationCurve.pose(for: .earDroop, progress: 1)

        XCTAssertEqual(start.earDroop, 0, accuracy: 0.01)
        XCTAssertEqual(end.earDroop, 0, accuracy: 0.01)
        XCTAssertGreaterThan(middle.earDroop, 0.9)
    }

    func testPerkUpNeverSetsEarDroopAndEarDroopNeverSetsBounce() {
        let perkUp = ReactionAnimationCurve.pose(for: .perkUp, progress: 0.5)
        let earDroop = ReactionAnimationCurve.pose(for: .earDroop, progress: 0.5)

        XCTAssertEqual(perkUp.earDroop, 0)
        XCTAssertEqual(earDroop.bounce, 0)
    }
}
