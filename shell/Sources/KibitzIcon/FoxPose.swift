import CoreGraphics

/// Ticket #22: the fox icon's pure, animatable visual state. `blink`/
/// `tailWag`/`bob` drive the continuous idle loop (`FoxIdleAnimation`);
/// `earDroop`/`bounce`/`headTilt` drive the two one-shot reaction
/// animations (`ReactionAnimationCurve`) and sit at zero otherwise. Shared
/// currency between this pure module and `FoxIconRenderer` (Sources/
/// kibitz), the untested AppKit glue that actually paints a given pose.
public struct FoxPose: Equatable {
    /// `0` = eyes fully open, `1` = fully closed (blinking).
    public var blink: CGFloat
    /// `-1...1`, how far the tail has swung from center.
    public var tailWag: CGFloat
    /// `-1...1`, the idle "breathing" bob's vertical offset.
    public var bob: CGFloat
    /// `0` = ears alert/upright, `1` = fully drooped (allowed→blocked reaction).
    public var earDroop: CGFloat
    /// `0` = resting height, `1` = full "perked up" bounce (blocked→allowed reaction).
    public var bounce: CGFloat
    /// `-1...1`, head tilt the renderer applies as a rotation.
    public var headTilt: CGFloat

    public init(blink: CGFloat, tailWag: CGFloat, bob: CGFloat, earDroop: CGFloat, bounce: CGFloat, headTilt: CGFloat) {
        self.blink = blink
        self.tailWag = tailWag
        self.bob = bob
        self.earDroop = earDroop
        self.bounce = bounce
        self.headTilt = headTilt
    }

    /// Fully at rest: eyes open, tail centered, no bob/droop/bounce/tilt.
    public static let neutral = FoxPose(blink: 0, tailWag: 0, bob: 0, earDroop: 0, bounce: 0, headTilt: 0)
}
