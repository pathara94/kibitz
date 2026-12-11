import AppKit
import KibitzIcon

/// A minimal floating, borderless, always-on-top panel showing the
/// countdown text beside the floating icon (ticket #28). Thin, untested
/// OS/UI glue, consistent with this project's precedent (`ChatBubblePanel`,
/// `FloatingIconController`'s icon rendering are the same kind of thing) --
/// the actual placement decision is the pure, tested `CountdownLabelPlacement`
/// (KibitzIcon).
@MainActor
final class CountdownLabelPanel {
    private let panel: NSPanel
    private let label: NSTextField
    private let size: NSSize

    /// Ticket #21/#28's shared pattern: the floating icon's live frame,
    /// re-read every time this panel is about to be shown, not captured
    /// once -- the icon is draggable (#14).
    private let iconFrameProvider: () -> CGRect

    init(iconFrameProvider: @escaping () -> CGRect) {
        self.iconFrameProvider = iconFrameProvider
        let size = NSSize(width: 160, height: 20)
        self.size = size

        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false

        label = NSTextField(labelWithString: "")
        label.frame = NSRect(origin: .zero, size: size)
        label.alignment = .right // sits to the icon's left, per ticket #28 -- reads toward it
        label.font = NSFont.systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.isBordered = false
        label.drawsBackground = false
        panel.contentView = label
    }

    /// Shows `text`, replacing whatever was shown before, re-anchored to
    /// the icon's current position first.
    func show(_ text: String) {
        reposition()
        label.stringValue = text
        panel.orderFrontRegardless()
    }

    /// Hides the label entirely -- e.g. while the icon is blocked, or
    /// there's nothing to count down to yet.
    func hide() {
        panel.orderOut(nil)
    }

    private func reposition() {
        let iconFrame = iconFrameProvider()
        // Same multi-monitor fix as `ChatBubblePanel.reposition` (#21's
        // code-review finding): use the screen the icon actually sits on,
        // not whichever one has keyboard focus -- shared via `ScreenLookup`.
        let screenFrame = ScreenLookup.visibleFrame(containing: iconFrame)
        let origin = CountdownLabelPlacement.origin(iconFrame: iconFrame, labelSize: size, screenFrame: screenFrame)
        panel.setFrameOrigin(origin)
    }
}
