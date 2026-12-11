import CoreGraphics

/// Ticket #28: where the countdown label should sit relative to the
/// floating icon's *current* frame (it's draggable, ticket #14) -- pure
/// geometry, no AppKit/`NSScreen`/`NSPanel`. `CountdownLabelPanel` is the
/// thin, untested glue that reads the real icon/screen frames and applies
/// this.
public enum CountdownLabelPlacement {
    /// Default gap (points) between the label's edge and the icon's.
    public static let defaultGap: CGFloat = 8

    /// Computes the label's origin from `iconFrame`, `labelSize`, and
    /// `screenFrame` (the screen's visible frame both are constrained to).
    ///
    /// Strategy: sit to the icon's *left*, vertically centered on the
    /// icon's own height (per explicit feedback: "to the left of the fox"),
    /// unless there's no room there (the icon's been dragged near the left
    /// edge of the screen), in which case it falls back to the icon's
    /// right instead, clamped on-screen either way.
    public static func origin(iconFrame: CGRect, labelSize: CGSize, screenFrame: CGRect, gap: CGFloat = defaultGap) -> CGPoint {
        let leftX = iconFrame.minX - gap - labelSize.width
        let originX: CGFloat
        if leftX >= screenFrame.minX {
            originX = leftX
        } else {
            let rightX = iconFrame.maxX + gap
            let maxX = screenFrame.maxX - labelSize.width
            originX = maxX >= screenFrame.minX ? min(rightX, maxX) : screenFrame.minX
        }

        let originY = iconFrame.midY - labelSize.height / 2
        return CGPoint(x: originX, y: originY)
    }
}
