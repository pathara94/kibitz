import CoreGraphics

/// Ticket #22: pure placement for the floating icon's secondary allowed/
/// blocked badge (see `IconCategory`/`FloatingIconController`) -- only its
/// size and position relative to the fox icon are this type's concern, so
/// this is deliberately just layout math, not a rendering concern. Which
/// image is drawn into the frame (a green binocular for allowed as of
/// ticket #29, the pre-#22 red xmark-shield for blocked) lives in
/// `FoxIconRenderer` and doesn't affect this layout math.
public enum BadgeLayout {
    /// The badge's size as a fraction of the icon's own size -- comfortably
    /// under half, so it reads as a small accent rather than competing
    /// with the fox for attention (the acceptance criterion that the
    /// badge be "visibly smaller than the fox").
    public static let sizeFraction: CGFloat = 0.42

    /// Places the badge in the icon's bottom-right corner, flush with the
    /// edges so it sits "alongside/on" the fox rather than overlapping its
    /// face, and fully inside the icon's own bounds at every requested size.
    public static func frame(forIconSize iconSize: CGSize) -> CGRect {
        let badgeSize = CGSize(width: iconSize.width * sizeFraction, height: iconSize.height * sizeFraction)
        let origin = CGPoint(x: iconSize.width - badgeSize.width, y: 0)
        return CGRect(origin: origin, size: badgeSize)
    }
}
