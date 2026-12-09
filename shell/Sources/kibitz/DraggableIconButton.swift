import AppKit
import KibitzSettings

/// `NSButton` subclass implementing the floating icon's click-vs-drag
/// gesture (ticket #14).
///
/// `NSButton`'s own `mouseDown(with:)` runs a self-contained cell-tracking
/// loop: it highlights the button for the duration of the press and
/// fires `action` on mouse-up, but it never forwards `mouseDragged`
/// events to the view while that loop is running. That's also exactly
/// why `NSPanel.isMovableByWindowBackground` doesn't help here (per this
/// ticket's notes): the button's content view covers the entire panel, so
/// `NSButton`'s own tracking claims the mouse-down before a background
/// drag ever gets a chance to start.
///
/// Overriding all three mouse events here -- and deliberately *not*
/// calling `super.mouseDown`/`super.mouseDragged`/`super.mouseUp` -- opts
/// this button out of that built-in tracking entirely, replacing it with
/// manual tracking that can both move the panel live during a drag and
/// still fire the normal click action for a plain click. The
/// click-vs-drag decision itself is `KibitzSettings.DragGestureClassifier`
/// (a pure, unit-tested function); everything in this file is real
/// `NSEvent`/`NSWindow` mouse-tracking glue and isn't unit-tested,
/// consistent with this project's `*WindowController`/`*Panel` precedent.
final class DraggableIconButton: NSButton {
    /// Called once per completed drag (i.e. once `mouseUp` fires after the
    /// gesture crossed `DragGestureClassifier`'s threshold), so
    /// `FloatingIconController` can persist the panel's new position.
    /// Deliberately not called for a plain click, which hasn't moved the
    /// panel and so has nothing new to persist.
    var onDragEnd: (() -> Void)?

    /// Mouse-down location and the panel's frame origin at that moment,
    /// both in screen coordinates -- `nil` whenever no gesture is in
    /// progress. Both captured once, at mouse-down, rather than re-read on
    /// every `mouseDragged` from the window's own (already-moved) frame,
    /// so a fast drag can't accumulate rounding error by repeatedly
    /// re-deriving the delta from an already-updated base.
    private var dragStart: NSPoint?
    private var panelOriginAtDragStart: NSPoint?

    /// Latched the first time a `mouseDragged` event crosses
    /// `DragGestureClassifier`'s threshold, and never reset until the
    /// next `mouseDown` -- so a drag that doubles back near its start
    /// point before mouse-up still reads as a drag, not a click.
    private var didExceedDragThreshold = false

    override func mouseDown(with event: NSEvent) {
        dragStart = NSEvent.mouseLocation
        panelOriginAtDragStart = window?.frame.origin
        didExceedDragThreshold = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart, let panelOriginAtDragStart, let window else { return }
        let current = NSEvent.mouseLocation

        if !didExceedDragThreshold {
            didExceedDragThreshold = DragGestureClassifier.hasExceededThreshold(
                from: CGPoint(x: dragStart.x, y: dragStart.y),
                to: CGPoint(x: current.x, y: current.y)
            )
        }
        guard didExceedDragThreshold else { return }

        let newOrigin = NSPoint(
            x: panelOriginAtDragStart.x + (current.x - dragStart.x),
            y: panelOriginAtDragStart.y + (current.y - dragStart.y)
        )
        window.setFrameOrigin(newOrigin)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            dragStart = nil
            panelOriginAtDragStart = nil
        }
        if didExceedDragThreshold {
            onDragEnd?()
        } else {
            // A plain click never crossed the drag threshold -- fire the
            // action/target NSButton's own tracking would have fired on
            // mouse-up, since overriding mouseDown above skipped that
            // tracking entirely.
            sendAction(action, to: target)
        }
    }
}
