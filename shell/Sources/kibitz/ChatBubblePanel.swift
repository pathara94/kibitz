import AppKit
import KibitzChat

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
        panel.isOpaque = false
        panel.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95)
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false

        label = NSTextField(wrappingLabelWithString: "")
        label.frame = NSRect(x: 12, y: 12, width: size.width - 24, height: size.height - 24)
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        label.font = NSFont.systemFont(ofSize: 14)
        panel.contentView?.addSubview(label)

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
