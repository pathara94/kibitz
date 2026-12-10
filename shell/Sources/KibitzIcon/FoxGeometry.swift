import CoreGraphics

/// Ticket #22: pure geometry for the floating icon's fox mascot -- an
/// original "small orange fox, big eyes, friendly" shape, deliberately
/// not a recreation of any specific existing character. Expressed with
/// plain CoreGraphics types as a function of a size and `FoxPose`, so
/// it's testable without AppKit, mirroring `ChatBubbleGeometry.shape`
/// (KibitzChat)'s precedent for the chat bubble's own shape. The ear and
/// tail -- the two elements this ticket's reaction animations move --
/// are triangular/curved, following `ChatBubbleShape`'s own three-point
/// triangle idiom for its tail. `FoxIconRenderer` (Sources/kibitz) is the
/// thin, untested glue that turns this into actual filled
/// `NSBezierPath`s on screen.
public struct FoxEarShape: Equatable {
    public let baseLeft: CGPoint
    public let baseRight: CGPoint
    public let tip: CGPoint

    public init(baseLeft: CGPoint, baseRight: CGPoint, tip: CGPoint) {
        self.baseLeft = baseLeft
        self.baseRight = baseRight
        self.tip = tip
    }
}

public struct FoxShape: Equatable {
    public let headRect: CGRect
    public let leftEar: FoxEarShape
    public let rightEar: FoxEarShape
    public let leftEye: CGRect
    public let rightEye: CGRect
    public let snoutRect: CGRect
    public let tailBase: CGPoint
    public let tailControl: CGPoint
    public let tailTip: CGPoint

    public init(
        headRect: CGRect,
        leftEar: FoxEarShape,
        rightEar: FoxEarShape,
        leftEye: CGRect,
        rightEye: CGRect,
        snoutRect: CGRect,
        tailBase: CGPoint,
        tailControl: CGPoint,
        tailTip: CGPoint
    ) {
        self.headRect = headRect
        self.leftEar = leftEar
        self.rightEar = rightEar
        self.leftEye = leftEye
        self.rightEye = rightEye
        self.snoutRect = snoutRect
        self.tailBase = tailBase
        self.tailControl = tailControl
        self.tailTip = tailTip
    }
}

public enum FoxGeometry {
    /// The head's diameter as a fraction of the icon's shorter side,
    /// chosen to leave comfortable room above/beside it for the ears and
    /// tail (including at the extremes of `bounce`/`earDroop`) without
    /// the icon's requested size clipping them.
    public static let headSizeFraction: CGFloat = 0.58

    public static func shape(for size: CGSize, pose: FoxPose = .neutral) -> FoxShape {
        let headDiameter = min(size.width, size.height) * headSizeFraction

        // The idle "breathing" bob and the one-shot "perk up" bounce both
        // lift the head vertically; bounce is the larger of the two since
        // it's a brief, emphatic gesture rather than a continuous subtle one.
        let verticalOffset = pose.bob * headDiameter * 0.05 + pose.bounce * headDiameter * 0.14

        let headRect = CGRect(
            x: (size.width - headDiameter) / 2,
            y: (size.height - headDiameter) / 2 + verticalOffset,
            width: headDiameter,
            height: headDiameter
        )

        let earWidth = headDiameter * 0.34
        let earFullHeight = headDiameter * 0.4
        // Drooping shrinks the ear's effective height and slides its tip
        // outward/down, as if it's folding over against the head -- `0`
        // is alert/upright, `1` is fully flopped.
        let earHeight = earFullHeight * (1 - 0.8 * pose.earDroop)
        let earOutwardDrift = earWidth * 0.5 * pose.earDroop

        let leftBaseX = headRect.minX + headDiameter * 0.24
        let rightBaseX = headRect.maxX - headDiameter * 0.24
        let earBaseY = headRect.maxY - headDiameter * 0.1

        let leftEar = FoxEarShape(
            baseLeft: CGPoint(x: leftBaseX - earWidth / 2, y: earBaseY),
            baseRight: CGPoint(x: leftBaseX + earWidth / 2, y: earBaseY),
            tip: CGPoint(x: leftBaseX - earOutwardDrift, y: earBaseY + earHeight)
        )
        let rightEar = FoxEarShape(
            baseLeft: CGPoint(x: rightBaseX - earWidth / 2, y: earBaseY),
            baseRight: CGPoint(x: rightBaseX + earWidth / 2, y: earBaseY),
            tip: CGPoint(x: rightBaseX + earOutwardDrift, y: earBaseY + earHeight)
        )

        let eyeWidth = headDiameter * 0.16
        let eyeMaxHeight = headDiameter * 0.17
        // Never fully zero, so a "closed" eye still reads as a thin line
        // rather than disappearing entirely.
        let eyeHeight = max(eyeMaxHeight * (1 - pose.blink), eyeMaxHeight * 0.08)
        let eyeY = headRect.midY + headDiameter * 0.04
        let leftEye = CGRect(x: leftBaseX - eyeWidth / 2, y: eyeY - eyeHeight / 2, width: eyeWidth, height: eyeHeight)
        let rightEye = CGRect(x: rightBaseX - eyeWidth / 2, y: eyeY - eyeHeight / 2, width: eyeWidth, height: eyeHeight)

        let snoutWidth = headDiameter * 0.4
        let snoutHeight = headDiameter * 0.32
        let snoutRect = CGRect(
            x: headRect.midX - snoutWidth / 2,
            y: headRect.minY - snoutHeight * 0.1,
            width: snoutWidth,
            height: snoutHeight
        )

        let tailLength = headDiameter * 0.85
        let tailBase = CGPoint(x: headRect.minX + headDiameter * 0.1, y: headRect.midY - headDiameter * 0.02)
        // Wagging swings the tail's tip (and its curve control point)
        // above/below the base, +/- ~32 degrees.
        let wagAngle = Double(pose.tailWag) * (Double.pi / 5.6)
        let tailTip = CGPoint(
            x: tailBase.x - CGFloat(cos(wagAngle)) * tailLength,
            y: tailBase.y + CGFloat(sin(wagAngle)) * tailLength
        )
        let tailControl = CGPoint(x: tailBase.x - tailLength * 0.55, y: tailBase.y - headDiameter * 0.3)

        return FoxShape(
            headRect: headRect,
            leftEar: leftEar,
            rightEar: rightEar,
            leftEye: leftEye,
            rightEye: rightEye,
            snoutRect: snoutRect,
            tailBase: tailBase,
            tailControl: tailControl,
            tailTip: tailTip
        )
    }
}
