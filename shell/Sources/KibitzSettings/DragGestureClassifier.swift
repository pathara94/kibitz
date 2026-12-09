import CoreGraphics

/// Pure click-vs-drag decision for the floating icon's custom mouse
/// tracking (ticket #14). `NSButton`'s own tracking fires its action on
/// every mouse-up regardless of movement, so `DraggableIconButton` (see
/// `shell/Sources/kibitz/FloatingIconController.swift`) needs its own rule
/// for when enough movement happened to call it a drag instead of a
/// click.
///
/// Meant to be checked on every `mouseDragged` event against the
/// *original* mouse-down point (not the previous drag position), so a
/// slow, deliberate multi-step drag is caught just as reliably as one
/// fast flick, and so the caller can latch "this is now a drag" the first
/// time it returns `true` and keep treating it as a drag even if the
/// mouse doubles back near its start point before mouse-up.
///
/// Distance alone, with no duration component, is deliberately all this
/// checks: a press-and-hold with no movement should read as a click no
/// matter how long it's held (that's what the Settings/Quit menu is for),
/// and -- checked continuously during the gesture rather than only once at
/// mouse-up -- a real drag is already caught the moment it crosses the
/// threshold, so no case remains where elapsed time alone would change
/// the answer.
public enum DragGestureClassifier {
    /// In points, in screen coordinates. Small enough that an intentional
    /// drag is never mistaken for a click, large enough that the
    /// sub-pixel jitter a trackpad/mouse reports even while "stationary"
    /// never spuriously pops the icon into drag mode on what the user
    /// experiences as a plain click.
    public static let dragThreshold: CGFloat = 4

    /// Squared-distance comparison (no `sqrt`) against `dragThreshold`.
    public static func hasExceededThreshold(from start: CGPoint, to current: CGPoint) -> Bool {
        let dx = current.x - start.x
        let dy = current.y - start.y
        return (dx * dx + dy * dy) > dragThreshold * dragThreshold
    }
}
