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
    /// Ticket #19: now mutated at runtime too (between a real comment's
    /// normal fill and the ambient-filler tier's dimmer one), so changing
    /// it must trigger a redraw -- `draw(_:)` isn't re-run automatically
    /// just because a property changed.
    var fillColor: NSColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95) {
        didSet { needsDisplay = true }
    }

    /// Which edge/corner the tail points toward -- ticket #21 sets both
    /// of these afresh before every `show`/`showAmbientCheckIn`/
    /// `showLiveTranscript` call, from `ChatBubbleAnchoring.anchor`'s
    /// decision based on the floating icon's *current* (draggable, #14)
    /// frame, rather than the fixed `.bottom`/`.bottomRight` ticket #15
    /// originally hardcoded here.
    var tailEdge: ChatBubbleTailEdge = .bottom {
        didSet { needsDisplay = true }
    }
    var tailCorner: ChatBubbleTailCorner = .bottomRight {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = ChatBubbleGeometry.shape(for: bounds.size, tailEdge: tailEdge, tailCorner: tailCorner)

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
    private let size: NSSize
    private let padding: CGFloat = 12

    /// Ticket #21: the floating icon's current frame, read live (not
    /// cached) every time this bubble is about to be shown -- the icon
    /// is draggable (#14), so a position captured once at construction
    /// would go stale the moment the user drags it.
    private let iconFrameProvider: () -> CGRect

    /// The bubble's normal fill (a real judged comment, or ticket #26's
    /// text-only acknowledgement/error-fallback tier -- both go through
    /// `show`, so both look the same as each other, just as before #19).
    private static let normalFillColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95)

    /// Ticket #19: the ambient-filler tier's dimmer fill/text, so it reads
    /// as visibly lighter-weight than a real comment or a reply
    /// acknowledgement, without needing a second window/panel -- there's
    /// still only ever one bubble, replaced in place either way.
    private static let ambientFillColor = NSColor.windowBackgroundColor.withAlphaComponent(0.5)
    private static let ambientTextAlpha: CGFloat = 0.6

    private static let normalFont = NSFont.systemFont(ofSize: 14)
    /// Ticket #24: italic, so the live transcript preview is visibly
    /// distinct from both a real comment and the ambient-filler tier at a
    /// glance -- on top of `LiveTranscriptDisplay`'s "You: " text prefix,
    /// which is what actually prevents it from reading as kibitz's own
    /// words rather than yours.
    private static let liveTranscriptFont = NSFontManager.shared.convert(normalFont, toHaveTrait: .italicFontMask)

    /// `iconFrameProvider` (ticket #21) supplies the floating icon's
    /// live frame, re-read before every show call -- see
    /// `AppDelegate.setUpGlanceLoop`, which passes a closure reading
    /// `floatingIcon.currentFrame`.
    init(iconFrameProvider: @escaping () -> CGRect) {
        self.iconFrameProvider = iconFrameProvider
        let size = NSSize(width: 320, height: 90)
        self.size = size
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

        label = NSTextField(wrappingLabelWithString: "")
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        label.font = NSFont.systemFont(ofSize: 14)
        bubbleView.addSubview(label)
        // No initial frame/position here (ticket #21 removed the old
        // fixed-top-right-corner placement) -- `reposition()` sets both
        // the label's frame and the panel's origin from the icon's live
        // position before every `show`/`showAmbientCheckIn`/
        // `showLiveTranscript` call, so nothing is ever actually visible
        // on screen with a stale/default position.
    }

    /// Re-anchors the bubble to the floating icon's *current* frame
    /// (ticket #21) -- called at the start of every show method, so the
    /// bubble always reflects where the icon is *right now*, including
    /// after a drag (#14) that happened since the last message.
    private func reposition() {
        let iconFrame = iconFrameProvider()
        // Code-review finding: `NSScreen.main` is whichever screen is
        // currently receiving keyboard events, not necessarily the one
        // the (draggable, #14) icon actually sits on -- on a multi-
        // monitor setup those can differ, which would clamp/anchor the
        // bubble against the wrong screen's bounds. Find the screen the
        // icon's frame actually intersects instead, same pattern already
        // used for this exact problem in `KibitzGlance/WindowCapture.swift`.
        let screenFrame = (NSScreen.screens.first { $0.frame.intersects(iconFrame) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let anchor = ChatBubbleAnchoring.anchor(
            iconFrame: iconFrame, bubbleSize: size, screenFrame: screenFrame
        )
        panel.setFrameOrigin(anchor.origin)
        bubbleView.tailEdge = anchor.tailEdge
        bubbleView.tailCorner = anchor.tailCorner

        // The label is laid out against the bubble's *body* rect (not
        // the full panel size), so its padding stays correct regardless
        // of how much of which edge the tail consumes, and regardless of
        // whether the tail is on the top or bottom this time -- it never
        // overlaps the tail.
        let shape = ChatBubbleGeometry.shape(for: size, tailEdge: anchor.tailEdge, tailCorner: anchor.tailCorner)
        label.frame = shape.bodyRect.insetBy(dx: padding, dy: padding)
    }

    /// Shows `message`'s text, replacing whatever was shown before --
    /// always at full, normal weight, even if an ambient filler (below)
    /// was showing a moment ago.
    func show(_ message: ChatBubbleMessage) {
        reposition()
        bubbleView.fillColor = Self.normalFillColor
        label.alphaValue = 1.0
        label.font = Self.normalFont
        label.stringValue = message.text
        panel.orderFrontRegardless()
    }

    /// Shows `message`'s filler text with a visibly dimmer treatment
    /// (ticket #19) -- distinct from both a real judged comment and
    /// ticket #26's text-only acknowledgement tier (both rendered via
    /// `show`), so a glance at the bubble tells you which tier you're
    /// looking at without reading the words. Replaces whatever was shown
    /// before, same single-slot semantics as `show`.
    func showAmbientCheckIn(_ message: AmbientCheckInMessage) {
        reposition()
        bubbleView.fillColor = Self.ambientFillColor
        label.alphaValue = Self.ambientTextAlpha
        label.font = Self.normalFont
        label.stringValue = message.text
        panel.orderFrontRegardless()
    }

    /// Shows the live, in-progress voice transcript (ticket #24) -- full
    /// opacity/normal fill (it's active, not passive filler), but italic
    /// and "You: "-prefixed (`LiveTranscriptDisplay`) so it's clearly
    /// distinguishable from kibitz's own words. Replaces whatever was
    /// shown before, same single-slot semantics as `show`; the *next*
    /// real comment, ambient filler, or transcript update naturally
    /// replaces this in turn.
    func showLiveTranscript(_ transcript: String) {
        reposition()
        bubbleView.fillColor = Self.normalFillColor
        label.alphaValue = 1.0
        label.font = Self.liveTranscriptFont
        label.stringValue = LiveTranscriptDisplay.text(for: transcript)
        panel.orderFrontRegardless()
    }

    /// Shows a one-time, fixed-text startup warning (ticket #27) -- e.g.
    /// `VoiceInputStartupWarning.text` when `FnKeyEventTap` couldn't be
    /// started. Deliberately takes a plain `String` rather than going
    /// through `show(_:)`'s `ChatBubbleMessage`: that type's `outcome`
    /// field is Judge-taxonomy-specific (silence/acknowledgement/advice/
    /// question, per GLOSSARY.md), and a startup warning is a local
    /// Shell-side condition the Brain never sees or produces, not a judged
    /// outcome. Same normal, full-weight treatment as `show`, since this
    /// names a real, actionable problem rather than passive filler.
    func showStartupWarning(_ text: String) {
        reposition()
        bubbleView.fillColor = Self.normalFillColor
        label.alphaValue = 1.0
        label.font = Self.normalFont
        label.stringValue = text
        panel.orderFrontRegardless()
    }
}
