import AppKit
import KibitzIcon

/// Turns a `FoxPose` (KibitzIcon) plus the current allowed/blocked badge
/// state into the floating icon's actual on-screen `NSImage` (ticket
/// #22). This is the one part of the new icon rendering that isn't unit
/// tested -- it touches `NSBezierPath`/`NSImage` drawing directly,
/// consistent with this project's firm precedent of leaving that kind of
/// AppKit glue untested (see `ChatBubbleView.draw`'s and
/// `FloatingIconController.apply`'s doc comments for the same precedent
/// applied elsewhere).
///
/// The fox's own fill colors are fixed regardless of `badge` -- only the
/// small badge drawn on top changes with allowed/blocked state, per the
/// ticket's "fox's own coloring does not change" requirement. The blocked
/// badge reuses the pre-#22 xmark-shield SF Symbol as-is (same symbol
/// name/color `FloatingIconController` used before); the allowed badge
/// was switched from the pre-#22 checkmark-shield to a green binocular
/// (`binoculars.fill`, ticket #29) -- thematically, "allowed" means
/// kibitz is actively watching. Both are just resized/repositioned via
/// `BadgeLayout`.
enum FoxIconRenderer {
    private static let furColor = NSColor(calibratedRed: 0.90, green: 0.47, blue: 0.14, alpha: 1.0)
    private static let darkFurColor = NSColor(calibratedRed: 0.72, green: 0.34, blue: 0.10, alpha: 1.0)
    private static let creamColor = NSColor(calibratedRed: 0.99, green: 0.96, blue: 0.90, alpha: 1.0)

    static func image(size: NSSize, pose: FoxPose, badge: IconCategory) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            drawFox(in: rect, pose: pose)
            drawBadge(in: rect, badge: badge)
            return true
        }
    }

    private static func drawFox(in rect: NSRect, pose: FoxPose) {
        let shape = FoxGeometry.shape(for: rect.size, pose: pose)

        NSGraphicsContext.saveGraphicsState()
        if pose.headTilt != 0 {
            let transform = NSAffineTransform()
            transform.translateX(by: rect.midX, yBy: rect.midY)
            transform.rotate(byRadians: Double(pose.headTilt) * (.pi / 10))
            transform.translateX(by: -rect.midX, yBy: -rect.midY)
            transform.concat()
        }

        // Tail, drawn first so the head overlaps its base.
        let tailPath = NSBezierPath()
        tailPath.move(to: shape.tailBase)
        tailPath.curve(to: shape.tailTip, controlPoint1: shape.tailControl, controlPoint2: shape.tailControl)
        tailPath.lineWidth = shape.headRect.width * 0.22
        tailPath.lineCapStyle = .round
        darkFurColor.setStroke()
        tailPath.stroke()
        let tailTipFluff = NSBezierPath(
            ovalIn: NSRect(x: shape.tailTip.x - shape.headRect.width * 0.1, y: shape.tailTip.y - shape.headRect.width * 0.1, width: shape.headRect.width * 0.2, height: shape.headRect.width * 0.2)
        )
        creamColor.setFill()
        tailTipFluff.fill()

        // Ears, as triangles (mirroring `ChatBubbleShape`'s own
        // three-point triangle for its tail).
        for ear in [shape.leftEar, shape.rightEar] {
            let earPath = NSBezierPath()
            earPath.move(to: ear.baseLeft)
            earPath.line(to: ear.tip)
            earPath.line(to: ear.baseRight)
            earPath.close()
            furColor.setFill()
            earPath.fill()
        }

        // Head.
        furColor.setFill()
        NSBezierPath(ovalIn: shape.headRect).fill()

        // Cheek/snout patch.
        creamColor.setFill()
        NSBezierPath(ovalIn: shape.snoutRect).fill()

        // Eyes -- big, per the "big eyes, friendly" brief.
        NSColor.black.setFill()
        NSBezierPath(ovalIn: shape.leftEye).fill()
        NSBezierPath(ovalIn: shape.rightEye).fill()

        NSGraphicsContext.restoreGraphicsState()
    }

    /// Pre-tinted once and reused on every frame -- `renderIcon()` calls
    /// into here on a 30fps repeating timer for as long as the icon is
    /// visible, so re-loading the SF Symbol and redoing the
    /// `lockFocus`/`unlockFocus` recolor on every single tick (almost
    /// always for the same, unchanged `badge`) would be pure waste.
    /// `draw(in:)` already scales an image to whatever rect it's given,
    /// so caching at the symbol's native size is fine regardless of the
    /// icon's own size.
    // Ticket #29: green binocular, not the pre-#22 checkmark-shield --
    // "allowed" means kibitz is actively watching/glancing, which a
    // binocular communicates more directly than a generic checkmark.
    // Verified at the real badge size (~18.5x18.5pt): renders clearly and
    // stays visually distinct from the blocked badge's shield shape below.
    private static let tintedAllowedBadge = tintedBadge(symbolName: "binoculars.fill", color: .systemGreen)
    private static let tintedBlockedBadge = tintedBadge(symbolName: "xmark.shield.fill", color: .systemRed)

    private static func drawBadge(in rect: NSRect, badge: IconCategory) {
        let badgeFrame = BadgeLayout.frame(forIconSize: rect.size)
        let image = badge == .allowed ? tintedAllowedBadge : tintedBlockedBadge
        image?.draw(in: badgeFrame)
    }

    private static func tintedBadge(symbolName: String, color: NSColor) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) else { return nil }
        return tinted(symbol, color: color)
    }

    /// Recolors a template SF Symbol image, the standard `lockFocus` +
    /// `.sourceAtop` recipe (keeps the symbol's own alpha shape, replaces
    /// its color) -- this is what `NSButton.contentTintColor` did for
    /// free when the badge was the button's whole image; now that it's
    /// one element composited into a larger `NSImage`, it needs doing by
    /// hand.
    private static func tinted(_ image: NSImage, color: NSColor) -> NSImage {
        guard let copy = image.copy() as? NSImage else { return image }
        copy.isTemplate = false
        copy.lockFocus()
        color.set()
        NSRect(origin: .zero, size: copy.size).fill(using: .sourceAtop)
        copy.unlockFocus()
        return copy
    }
}
