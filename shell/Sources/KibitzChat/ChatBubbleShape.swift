import CoreGraphics

/// Ticket #15: pure geometry for the chat bubble's cloud/speech-bubble
/// outline -- a rounded-rect "body" plus a small triangular "tail" that
/// pokes out of one bottom corner, pointing toward wherever the floating
/// icon is. Expressed with plain CoreGraphics types (no `NSBezierPath`/
/// `NSView`) so it's a pure function of a size and a tail corner, testable
/// without AppKit or a real window; `ChatBubblePanel`'s `ChatBubbleView`
/// is the thin, untested glue that turns this into an actual filled
/// `NSBezierPath` on screen.

/// Which bottom corner the tail points toward.
///
/// Only `.bottomRight` is used today, matching `FloatingIconController`'s
/// current fixed bottom-right corner (the chat bubble itself sits
/// top-right, so the tail points down-and-right, roughly toward the
/// icon). `.bottomLeft` exists because the geometry is otherwise
/// symmetric and costs nothing extra to support, not because anything
/// uses it yet. If/when the floating icon becomes draggable (ticket
/// #14), making the tail track the icon's *live* position -- rather
/// than just picking one of these two fixed corners -- would be a
/// natural follow-up, but is out of scope for this ticket.
public enum ChatBubbleTailCorner: Equatable {
    case bottomRight
    case bottomLeft
}

/// The bubble's outline, decomposed into the pieces `ChatBubbleView` needs
/// to build an `NSBezierPath`: a rounded rect for the body, and three
/// points for the tail triangle (`tailBaseLeft` and `tailBaseRight` sit
/// exactly on the body's bottom edge; `tailTip` is the point below it).
/// The two base points are kept separate from the body path here, since
/// appending the tail as a second closed subpath (rather than fusing the
/// outlines into one polygon) is what lets the fill render seamlessly
/// despite the body's rounded corners -- see `ChatBubbleView`.
public struct ChatBubbleShape: Equatable {
    public let bodyRect: CGRect
    public let cornerRadius: CGFloat
    public let tailBaseLeft: CGPoint
    public let tailBaseRight: CGPoint
    public let tailTip: CGPoint

    public init(bodyRect: CGRect, cornerRadius: CGFloat, tailBaseLeft: CGPoint, tailBaseRight: CGPoint, tailTip: CGPoint) {
        self.bodyRect = bodyRect
        self.cornerRadius = cornerRadius
        self.tailBaseLeft = tailBaseLeft
        self.tailBaseRight = tailBaseRight
        self.tailTip = tailTip
    }
}

public enum ChatBubbleGeometry {
    public static let defaultCornerRadius: CGFloat = 16
    public static let defaultTailHeight: CGFloat = 14
    public static let defaultTailWidth: CGFloat = 20

    /// Computes a `ChatBubbleShape` that exactly fits `size` -- the body
    /// occupies the full width and all but `tailHeight` of the height,
    /// and the tail occupies the remaining strip along the bottom edge,
    /// so the body-plus-tail bounding box is exactly `size` with no
    /// extra margin the caller needs to account for separately.
    ///
    /// Assumes a bottom-left-origin, y-up coordinate system (AppKit's
    /// default, unflipped `NSView` space) -- the tail sits at the
    /// *bottom* of `size` (y near 0), with the body above it.
    public static func shape(
        for size: CGSize,
        tailCorner: ChatBubbleTailCorner,
        cornerRadius: CGFloat = defaultCornerRadius,
        tailHeight: CGFloat = defaultTailHeight,
        tailWidth: CGFloat = defaultTailWidth
    ) -> ChatBubbleShape {
        let bodyRect = CGRect(x: 0, y: tailHeight, width: size.width, height: size.height - tailHeight)

        // Keeps the tail's base clear of the body's rounded corners, so
        // it meets a straight run of the bottom edge rather than the
        // curve (which would otherwise leave a visible gap/seam).
        let margin = cornerRadius + tailWidth / 2 + 4
        let tailCenterX: CGFloat
        switch tailCorner {
        case .bottomRight:
            tailCenterX = size.width - margin
        case .bottomLeft:
            tailCenterX = margin
        }

        let baseLeft = CGPoint(x: tailCenterX - tailWidth / 2, y: tailHeight)
        let baseRight = CGPoint(x: tailCenterX + tailWidth / 2, y: tailHeight)
        // The tip leans further toward `tailCorner`'s side than the base
        // does, so the tail visually points that way instead of just
        // hanging straight down.
        let tipLean: CGFloat = tailCorner == .bottomRight ? tailWidth : -tailWidth
        let tip = CGPoint(x: tailCenterX + tipLean, y: 0)

        return ChatBubbleShape(bodyRect: bodyRect, cornerRadius: cornerRadius, tailBaseLeft: baseLeft, tailBaseRight: baseRight, tailTip: tip)
    }
}
