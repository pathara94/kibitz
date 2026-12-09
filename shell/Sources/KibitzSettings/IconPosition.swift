import CoreGraphics

/// The floating icon's on-screen position (ticket #14), persisted across
/// restarts by `IconPositionStore`. A small dedicated `Codable` type
/// rather than reusing `CGPoint`/`NSPoint` directly, since neither
/// conforms to `Codable` on its own.
public struct IconPosition: Codable, Equatable {
    public var x: CGFloat
    public var y: CGFloat

    public init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }
}

extension IconPosition {
    /// Clamps to `visibleFrame` so a position saved under one screen
    /// arrangement (e.g. an external monitor, since disconnected) can't
    /// strand the icon somewhere the current `NSScreen.main` can never
    /// show it -- this ticket's "don't strand the icon off-screen"
    /// acceptance criterion. `iconSize` keeps the *whole* icon on-screen,
    /// not just its origin corner, so the far/top edges are clamped to
    /// `visibleFrame.maxX - iconSize.width` / `.maxY - iconSize.height`
    /// rather than `.maxX`/`.maxY` themselves.
    ///
    /// Uses plain `min`/`max` rather than `ClosedRange.clamped(to:)` so a
    /// `visibleFrame` smaller than `iconSize` (a degenerate/tiny screen,
    /// where the "max" edge would be less than the "min" edge) can't
    /// construct an invalid range and trap. `max(min(x, maxEdge), minEdge)`
    /// -- `minEdge` applied *last* -- deliberately prefers pinning to the
    /// screen's near (`minX`/`minY`) edge in that degenerate case, rather
    /// than the other order, which would silently prefer the far edge
    /// instead.
    public func clamped(to visibleFrame: CGRect, iconSize: CGSize) -> IconPosition {
        let minX = visibleFrame.minX
        let maxX = visibleFrame.maxX - iconSize.width
        let minY = visibleFrame.minY
        let maxY = visibleFrame.maxY - iconSize.height
        return IconPosition(x: max(min(x, maxX), minX), y: max(min(y, maxY), minY))
    }
}
