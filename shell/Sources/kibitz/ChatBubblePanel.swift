import AppKit
import KibitzChat

/// Draws the chat bubble's actual cloud/speech-bubble outline (ticket
/// #15): a rounded-rect "body" plus a small triangular "tail", computed
/// by the pure `ChatBubbleGeometry.shape` (KibitzChat) and turned into a
/// real filled `NSBezierPath` here. This is the one part of ticket #15
/// that isn't unit-tested -- it's AppKit drawing glue, consistent with
/// this project's firm precedent of leaving `NSView.draw(_:)`/
/// `NSBezierPath` rendering untested (see `FloatingIconController.apply`'s
/// doc comment for the same precedent applied to `NSButton` rendering).
private final class ChatBubbleView: NSView {
    /// The bubble's fill -- the same semi-transparent system background
    /// color the label previously sat directly on top of, so readability
    /// against it is unchanged; it's now painted onto the bubble's own
    /// bezier path rather than the panel's rectangular background.
    var fillColor: NSColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95)

    /// Which corner the tail points toward. See
    /// `ChatBubbleTailCorner`'s doc comment (KibitzChat) for why this is
    /// `.bottomRight` -- the floating icon's current fixed corner --
    /// rather than something that tracks the icon live.
    var tailCorner: ChatBubbleTailCorner = .bottomRight

    override func draw(_ dirtyRect: NSRect) {
        let shape = ChatBubbleGeometry.shape(for: bounds.size, tailCorner: tailCorner)

        let path = NSBezierPath(roundedRect: shape.bodyRect, xRadius: shape.cornerRadius, yRadius: shape.cornerRadius)

        // Appended as a second closed subpath of the same `NSBezierPath`
        // (rather than filled as a separate path) so the two shapes
        // merge into one seamless fill under the default nonzero
        // winding rule, instead of leaving a visible seam where the
        // tail meets the body.
        let tail = NSBezierPath()
        tail.move(to: shape.tailBaseLeft)
        tail.line(to: shape.tailTip)
        tail.line(to: shape.tailBaseRight)
        tail.close()
        path.append(tail)

        fillColor.setFill()
        path.fill()
    }
}

/// A minimal floating, borderless, always-on-top panel showing the chat
/// bubble's current message. `show` always *replaces* the label's text in
/// place rather than adding a new label/window, so the panel itself never
/// introduces a backlog even though it's driven by `ChatBubbleState`, which
/// already guarantees there is only ever one current message to show.
/// Thin, untested OS/UI glue, consistent with this project's precedent
/// (`FloatingIconController`'s icon rendering is the same kind of thing).
@MainActor
final class ChatBubblePanel {
    private let panel: NSPanel
    private let label: NSTextField
    private let bubbleView: ChatBubbleView

    init() {
        let size = NSSize(width: 320, height: 90)
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hasShadow = true
        // Fully transparent panel background (matching
        // `FloatingIconController`'s panel) -- `bubbleView` below draws
        // the actual cloud/speech-bubble shape, including its own
        // background fill, so a non-transparent panel background would
        // otherwise show through as a plain rectangle around/behind it,
        // defeating the whole point of a non-rectangular outline.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false

        bubbleView = ChatBubbleView(frame: NSRect(origin: .zero, size: size))
        panel.contentView = bubbleView

        // The label is laid out against the bubble's *body* rect (not
        // the full panel size), so its padding stays correct regardless
        // of how much of the bottom edge the tail consumes -- it never
        // overlaps the tail.
        let shape = ChatBubbleGeometry.shape(for: size, tailCorner: bubbleView.tailCorner)
        let padding: CGFloat = 12
        label = NSTextField(wrappingLabelWithString: "")
        label.frame = shape.bodyRect.insetBy(dx: padding, dy: padding)
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        label.font = NSFont.systemFont(ofSize: 14)
        bubbleView.addSubview(label)

        // Top-right corner: `FloatingIconController`'s icon claims the
        // bottom-right corner, so the two floating windows never overlap.
        if let screenFrame = NSScreen.main?.visibleFrame {
            let origin = NSPoint(x: screenFrame.maxX - size.width - 24, y: screenFrame.maxY - size.height - 24)
            panel.setFrameOrigin(origin)
        }
    }

    /// Shows `message`'s text, replacing whatever was shown before.
    func show(_ message: ChatBubbleMessage) {
        label.stringValue = message.text
        panel.orderFrontRegardless()
    }
}
