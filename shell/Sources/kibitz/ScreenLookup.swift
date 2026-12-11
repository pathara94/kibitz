import AppKit

/// Finds the screen that actually contains/intersects `frame` -- not
/// necessarily `NSScreen.main` (whichever screen currently has keyboard
/// focus), which can differ from it on a multi-monitor setup. Shared by
/// `ChatBubblePanel` and `CountdownLabelPanel` (ticket #21's code-review
/// finding, since repeated verbatim for #28 rather than factored out the
/// first time): both anchor a floating panel relative to the floating
/// icon's frame and need the *icon's* screen, not whichever one the user
/// happens to be typing into. `KibitzGlance/WindowCapture.swift` does the
/// same lookup for a different purpose (picking a capture's pixel scale)
/// and is left separate, since it lives in a different module.
enum ScreenLookup {
    static func visibleFrame(containing frame: CGRect) -> CGRect {
        (NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }
}
