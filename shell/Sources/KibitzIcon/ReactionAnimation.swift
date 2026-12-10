import CoreGraphics

/// Ticket #22: the floating icon's allowed/blocked category, decoupled
/// from `KibitzAllowlist.IconState` (which also carries an identity
/// label this module has no business knowing about) -- per the ticket's
/// brief, the existing allowed/blocked detection logic only needs to
/// signal "a transition just happened" to this layer, never the other
/// way around. `FloatingIconController` (Sources/kibitz) maps its own
/// `IconState` down to this.
public enum IconCategory: Equatable {
    case allowed
    case blocked
}

/// Which one-shot reaction plays on a category transition.
public enum ReactionAnimation: Equatable {
    /// blocked -> allowed: a happy "perk up"/bounce.
    case perkUp
    /// allowed -> blocked: a head-tilt/ear-droop.
    case earDroop
}

public enum ReactionTransition {
    /// The reaction for a transition from `from` to `to`, or `nil` if the
    /// category didn't actually change (no reaction plays then).
    public static func reaction(from: IconCategory, to: IconCategory) -> ReactionAnimation? {
        guard from != to else { return nil }
        return to == .allowed ? .perkUp : .earDroop
    }
}

/// The one-shot pose for a reaction at a given point in its own
/// progress (`0` = just started, `1` = finished and about to hand back
/// to the idle loop). Both curves return to a fully neutral pose at
/// both ends, so the reaction always hands back to `FoxIdleAnimation`
/// cleanly with nothing left "stuck" mid-gesture.
public enum ReactionAnimationCurve {
    public static func pose(for reaction: ReactionAnimation, progress: Double) -> FoxPose {
        let p = min(max(progress, 0), 1)
        switch reaction {
        case .perkUp:
            let bounce = sin(p * Double.pi)
            let wag = sin(p * Double.pi * 4)
            return FoxPose(blink: 0, tailWag: CGFloat(wag) * 0.6, bob: 0, earDroop: 0, bounce: CGFloat(bounce), headTilt: 0)
        case .earDroop:
            let droop = sin(p * Double.pi)
            return FoxPose(blink: 0, tailWag: 0, bob: 0, earDroop: CGFloat(droop), bounce: 0, headTilt: CGFloat(-droop) * 0.5)
        }
    }
}
