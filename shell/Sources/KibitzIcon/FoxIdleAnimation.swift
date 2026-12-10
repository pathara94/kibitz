import CoreGraphics
import Foundation

/// Ticket #22: the continuous idle animation that runs the whole time
/// the floating icon is visible -- a combination of eye blinking,
/// tail-wag, and a gentle breathing-like bob, all driven off a single
/// elapsed-time value rather than independent timers, so the three
/// motions stay in sync and the mapping stays a pure, deterministic
/// function (`time -> FoxPose`) that's trivial to test without a real
/// `Timer`.
public enum FoxIdleAnimation {
    /// How often a blink happens.
    public static let blinkPeriod: TimeInterval = 4.0
    /// How long one blink (close-and-reopen) takes.
    public static let blinkDuration: TimeInterval = 0.24
    /// How long one full tail-wag cycle (left-right-left) takes.
    public static let tailWagPeriod: TimeInterval = 1.6
    /// How long one full breathing bob cycle (up-down) takes.
    public static let bobPeriod: TimeInterval = 2.4

    /// The idle pose at a given elapsed time. Reaction-only fields
    /// (`earDroop`, `bounce`, `headTilt`) are always zero here --
    /// `IconAnimationState` is what layers a one-shot reaction on top of
    /// this idle loop.
    public static func pose(at time: TimeInterval) -> FoxPose {
        let t = max(time, 0)

        let wag = sin(2 * Double.pi * t / tailWagPeriod)
        let bob = sin(2 * Double.pi * t / bobPeriod)

        let phase = t.truncatingRemainder(dividingBy: blinkPeriod)
        let blink: Double = phase < blinkDuration ? sin((phase / blinkDuration) * Double.pi) : 0

        return FoxPose(
            blink: CGFloat(blink),
            tailWag: CGFloat(wag),
            bob: CGFloat(bob),
            earDroop: 0,
            bounce: 0,
            headTilt: 0
        )
    }
}
