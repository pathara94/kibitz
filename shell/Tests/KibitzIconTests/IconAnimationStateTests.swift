import XCTest

@testable import KibitzIcon

/// Ticket #22: the state machine sequencing the fox icon's continuous
/// idle loop against its one-shot reaction animations. Driven by an
/// explicit `time: TimeInterval` throughout (never a real `Timer`), so
/// every transition is deterministic and testable --
/// `FloatingIconController` (Sources/kibitz) is the untested glue that
/// feeds it wall-clock time on a repeating `Timer`.
final class IconAnimationStateTests: XCTestCase {
    func testTheFirstCategoryUpdateDoesNotTriggerAReaction() {
        let state = IconAnimationState()

        state.updateCategory(.allowed, atTime: 0)

        XCTAssertEqual(state.pose(atTime: 0), FoxIdleAnimation.pose(at: 0))
    }

    func testBlockedToAllowedPlaysPerkUpThenReturnsToIdle() {
        let state = IconAnimationState(reactionDuration: 0.6)
        state.updateCategory(.blocked, atTime: 0)

        state.updateCategory(.allowed, atTime: 10)

        XCTAssertEqual(state.pose(atTime: 10).bounce, ReactionAnimationCurve.pose(for: .perkUp, progress: 0).bounce, accuracy: 0.0001)
        XCTAssertEqual(state.pose(atTime: 10.3).bounce, ReactionAnimationCurve.pose(for: .perkUp, progress: 0.5).bounce, accuracy: 0.0001)
        // Past the reaction's duration, it hands back to the idle loop.
        XCTAssertEqual(state.pose(atTime: 10.7), FoxIdleAnimation.pose(at: 10.7))
    }

    func testAllowedToBlockedPlaysEarDroopThenReturnsToIdle() {
        let state = IconAnimationState(reactionDuration: 0.6)
        state.updateCategory(.allowed, atTime: 0)

        state.updateCategory(.blocked, atTime: 5)

        XCTAssertEqual(state.pose(atTime: 5).earDroop, ReactionAnimationCurve.pose(for: .earDroop, progress: 0).earDroop, accuracy: 0.0001)
        XCTAssertEqual(state.pose(atTime: 5.3).earDroop, ReactionAnimationCurve.pose(for: .earDroop, progress: 0.5).earDroop, accuracy: 0.0001)
        XCTAssertEqual(state.pose(atTime: 5.7), FoxIdleAnimation.pose(at: 5.7))
    }

    func testRepeatingTheSameCategoryNeverTriggersAReaction() {
        let state = IconAnimationState()
        state.updateCategory(.allowed, atTime: 0)

        state.updateCategory(.allowed, atTime: 5)

        XCTAssertEqual(state.pose(atTime: 5), FoxIdleAnimation.pose(at: 5))
    }

    func testANewTransitionMidReactionReplacesTheOldOneImmediately() {
        let state = IconAnimationState(reactionDuration: 0.6)
        state.updateCategory(.blocked, atTime: 0)
        state.updateCategory(.allowed, atTime: 1) // starts perkUp

        // Before perkUp finishes, flip back to blocked -- earDroop should
        // take over right away, from its own progress 0, not perkUp's.
        state.updateCategory(.blocked, atTime: 1.2)

        XCTAssertEqual(state.pose(atTime: 1.2), ReactionAnimationCurve.pose(for: .earDroop, progress: 0))
    }
}
