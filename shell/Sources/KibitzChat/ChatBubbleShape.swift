import CoreGraphics

/// Ticket #15: pure geometry for the chat bubble's cloud/speech-bubble
/// outline -- a rounded-rect "body" plus a small triangular "tail" that
/// pokes out of one bottom corner, pointing toward wherever the floating
/// icon is. Expressed with plain CoreGraphics types (no `NSBezierPath`/
/// `NSView`) so it's a pure function of a size and a tail corner, testable
/// without AppKit or a real window; `ChatBubblePanel`'s `ChatBubbleView`
/// is the thin, untested glue that turns this into an actual filled
/// `NSBezierPath` on screen.

/// Which horizontal side the tail leans toward, along whichever edge
/// `tailEdge` puts it on. Named `bottomRight`/`bottomLeft` from ticket
/// #15, when the tail only ever sat on the bottom edge -- ticket #21
/// reuses the same two cases for the *top* edge too (see `tailEdge`
/// below) rather than introducing four differently-named cases; read
/// `.bottomRight` as "leans right" and `.bottomLeft` as "leans left"
/// regardless of which edge it's actually on.
public enum ChatBubbleTailCorner: Equatable {
    case bottomRight
    case bottomLeft
}

/// Which edge of the bubble the tail sits on (ticket #21). `.bottom`
/// (ticket #15's original, and still the default) has the tail pointing
/// down, for when the bubble is placed *above* the icon; `.top` points
/// up, for when it's placed *below* instead -- `ChatBubbleAnchoring`
/// picks whichever actually fits on screen given where the icon (now
/// draggable, ticket #14) currently is. Deliberately no `.left`/`.right`:
/// the floating icon can end up anywhere vertically, but a bubble this
/// size always fits *somewhere* above or below it on a real screen, so a
/// sideways tail was never actually needed to keep the bubble on-screen.
public enum ChatBubbleTailEdge: Equatable {
    case bottom
    case top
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
    /// and the tail occupies the remaining strip along `tailEdge`, so the
    /// body-plus-tail bounding box is exactly `size` with no extra margin
    /// the caller needs to account for separately.
    ///
    /// Assumes a bottom-left-origin, y-up coordinate system (AppKit's
    /// default, unflipped `NSView` space). With `tailEdge: .bottom`
    /// (the default, ticket #15's original behavior), the tail sits at
    /// the *bottom* of `size` (y near 0), body above it, pointing down.
    /// With `.top` (ticket #21), that's mirrored: tail at the *top*
    /// (y near `size.height`), body below it, pointing up.
    public static func shape(
        for size: CGSize,
        tailEdge: ChatBubbleTailEdge = .bottom,
        tailCorner: ChatBubbleTailCorner,
        cornerRadius: CGFloat = defaultCornerRadius,
        tailHeight: CGFloat = defaultTailHeight,
        tailWidth: CGFloat = defaultTailWidth
    ) -> ChatBubbleShape {
        let bodyRect: CGRect
        let tailBaseY: CGFloat
        let tailTipY: CGFloat
        switch tailEdge {
        case .bottom:
            bodyRect = CGRect(x: 0, y: tailHeight, width: size.width, height: size.height - tailHeight)
            tailBaseY = tailHeight
            tailTipY = 0
        case .top:
            bodyRect = CGRect(x: 0, y: 0, width: size.width, height: size.height - tailHeight)
            tailBaseY = size.height - tailHeight
            tailTipY = size.height
        }

        // Keeps the tail's base clear of the body's rounded corners, so
        // it meets a straight run of `tailEdge` rather than the curve
        // (which would otherwise leave a visible gap/seam).
        let margin = cornerRadius + tailWidth / 2 + 4
        let tailCenterX: CGFloat
        switch tailCorner {
        case .bottomRight:
            tailCenterX = size.width - margin
        case .bottomLeft:
            tailCenterX = margin
        }

        let baseLeft = CGPoint(x: tailCenterX - tailWidth / 2, y: tailBaseY)
        let baseRight = CGPoint(x: tailCenterX + tailWidth / 2, y: tailBaseY)
        // The tip leans further toward `tailCorner`'s side than the base
        // does, so the tail visually points that way instead of just
        // hanging straight toward/away from `tailEdge`.
        let tipLean: CGFloat = tailCorner == .bottomRight ? tailWidth : -tailWidth
        let tip = CGPoint(x: tailCenterX + tipLean, y: tailTipY)

        return ChatBubbleShape(bodyRect: bodyRect, cornerRadius: cornerRadius, tailBaseLeft: baseLeft, tailBaseRight: baseRight, tailTip: tip)
    }
}
