import Foundation

/// Ticket #22: sequences the fox icon's continuous idle loop
/// (`FoxIdleAnimation`) against its one-shot reaction animations
/// (`ReactionAnimationCurve`) as allowed/blocked transitions come in.
/// Deliberately takes `time` as an explicit parameter everywhere rather
/// than reading a clock itself, so it's a pure state machine testable
/// without a real `Timer` -- `FloatingIconController` (Sources/kibitz)
/// is the thin, untested glue that owns an actual repeating `Timer`,
/// reads wall-clock time each tick, and renders whatever `pose(atTime:)`
/// returns.
public final class IconAnimationState {
    public private(set) var category: IconCategory?
    private var activeReaction: ReactionAnimation?
    private var reactionStartTime: TimeInterval?
    public let reactionDuration: TimeInterval

    public init(reactionDuration: TimeInterval = 0.6) {
        self.reactionDuration = reactionDuration
    }

    /// Call whenever the allowed/blocked category is (re-)computed. A
    /// no-op if it's unchanged from last time; the very first call never
    /// triggers a reaction (there's no prior category to transition
    /// from), matching the ticket's "no change based on allowed/blocked
    /// state" requirement for the fox's own look, just applied here to
    /// avoid a reaction firing on startup.
    public func updateCategory(_ newCategory: IconCategory, atTime time: TimeInterval) {
        defer { category = newCategory }
        guard let current = category, current != newCategory else { return }
        activeReaction = ReactionTransition.reaction(from: current, to: newCategory)
        reactionStartTime = time
    }

    /// The pose to render at `time`: mid-reaction if one is still
    /// running, otherwise the idle loop. A reaction that has run past
    /// `reactionDuration` is cleared here and the idle pose returned,
    /// so the fox hands back to its idle loop exactly once, automatically.
    public func pose(atTime time: TimeInterval) -> FoxPose {
        if let reaction = activeReaction, let start = reactionStartTime {
            let elapsed = time - start
            if elapsed < reactionDuration {
                return ReactionAnimationCurve.pose(for: reaction, progress: elapsed / reactionDuration)
            }
            activeReaction = nil
            reactionStartTime = nil
        }
        return FoxIdleAnimation.pose(at: time)
    }
}
