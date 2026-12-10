import CoreGraphics

/// Ticket #21: where the chat bubble should sit, and which way its tail
/// should point, given the floating icon's *current* frame (it's draggable,
/// ticket #14, so this can be anywhere) -- rather than a fixed corner.
/// Pure geometry, no AppKit/`NSScreen`/`NSPanel` -- `ChatBubblePanel` is the
/// thin, untested glue that reads the real icon/screen frames and applies
/// this.
public struct ChatBubbleAnchor: Equatable {
    public let origin: CGPoint
    public let tailEdge: ChatBubbleTailEdge
    public let tailCorner: ChatBubbleTailCorner

    public init(origin: CGPoint, tailEdge: ChatBubbleTailEdge, tailCorner: ChatBubbleTailCorner) {
        self.origin = origin
        self.tailEdge = tailEdge
        self.tailCorner = tailCorner
    }
}

public enum ChatBubbleAnchoring {
    /// Default gap (points) between the bubble's edge and the icon's,
    /// so the tail doesn't visually touch/overlap the icon itself.
    public static let defaultGap: CGFloat = 12

    /// Computes a `ChatBubbleAnchor` from `iconFrame` (the floating icon's
    /// current on-screen frame), `bubbleSize`, and `screenFrame` (the
    /// screen's visible frame the icon/bubble are constrained to).
    ///
    /// Strategy: place the bubble directly above the icon, tail pointing
    /// down (`.bottom`, ticket #15's original orientation) -- unless
    /// there isn't room above (the icon's been dragged near the top of
    /// the screen), in which case it goes below instead, tail pointing
    /// up (`.top`). Horizontally, it's centered over the icon, then
    /// clamped to stay fully on screen; the tail leans toward whichever
    /// side the icon actually ends up on relative to the bubble's final
    /// (possibly clamped) position, so it still visually points at the
    /// icon even when the clamp shifted the bubble sideways.
    public static func anchor(
        iconFrame: CGRect, bubbleSize: CGSize, screenFrame: CGRect, gap: CGFloat = defaultGap
    ) -> ChatBubbleAnchor {
        let tailEdge: ChatBubbleTailEdge
        let originY: CGFloat
        let aboveY = iconFrame.maxY + gap
        if aboveY + bubbleSize.height <= screenFrame.maxY {
            tailEdge = .bottom
            originY = aboveY
        } else {
            tailEdge = .top
            originY = max(screenFrame.minY, iconFrame.minY - gap - bubbleSize.height)
        }

        let desiredX = iconFrame.midX - bubbleSize.width / 2
        let minX = screenFrame.minX
        let maxX = screenFrame.maxX - bubbleSize.width
        // `maxX` can be less than `minX` if `bubbleSize` is wider than
        // the screen itself -- not a real scenario on an actual display,
        // but clamping `minX...maxX` would crash (an invalid range) if it
        // ever happened, so fall back to `minX` rather than risk that.
        let originX = maxX >= minX ? min(max(desiredX, minX), maxX) : minX

        let bubbleCenterX = originX + bubbleSize.width / 2
        let tailCorner: ChatBubbleTailCorner = iconFrame.midX >= bubbleCenterX ? .bottomRight : .bottomLeft

        return ChatBubbleAnchor(origin: CGPoint(x: originX, y: originY), tailEdge: tailEdge, tailCorner: tailCorner)
    }
}
