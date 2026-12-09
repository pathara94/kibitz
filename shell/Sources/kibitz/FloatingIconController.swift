import AppKit
import KibitzAllowlist
import KibitzFocus
import KibitzSettings

/// The floating icon status indicator (ticket #6, revised in commit
/// 4afc25b to an actual on-screen floating `NSPanel` rather than a
/// menu-bar `NSStatusItem`, and in ticket #14 to a draggable, position-
/// persisting one). Polls the focused app/site on a short timer via the
/// shared `KibitzFocus.FocusDetection`, runs it through the pure
/// `AllowlistMatch`/`IconState` seam the tests exercise, and updates the
/// icon accordingly -- entirely Shell-local, no Brain round-trip.
@MainActor
final class FloatingIconController {
    private let panel: NSPanel
    private let button: DraggableIconButton
    private let allowlist: [AllowlistEntry]
    private let sharedSettings: SharedSettings
    private var timer: Timer?
    private var lastAppliedState: IconState?

    /// The settings panel (ticket #13), reachable by clicking the floating
    /// icon -- constructed lazily on first open and kept alive afterward
    /// rather than rebuilt every time, so its window controller (and its
    /// NSWindow) aren't torn down and recreated on every click.
    private var settingsWindowController: SettingsWindowController?

    init(allowlist: [AllowlistEntry], sharedSettings: SharedSettings) {
        self.allowlist = allowlist
        self.sharedSettings = sharedSettings

        let size = NSSize(width: 44, height: 44)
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
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false

        button = DraggableIconButton(frame: NSRect(origin: .zero, size: size))
        button.isBordered = false
        button.imageScaling = .scaleProportionallyUpOrDown
        panel.contentView?.addSubview(button)

        // Ticket #14: restore wherever the user last dragged the icon to,
        // falling back to the historical bottom-right corner (`ChatBubblePanel`
        // claims the top-right corner, so the two floating windows never
        // overlap) if it's never been dragged, or the saved file is
        // missing/corrupt (`IconPositionStore.load`'s fail-safe `nil`).
        // Either way, clamp to the *current* screen so a position saved
        // under a since-disconnected external monitor can't strand the
        // icon somewhere this screen can never show it.
        let restoredPosition = IconPositionStore.load(from: IconPositionStore.defaultPath)
        let visibleFrame = NSScreen.main?.visibleFrame ?? NSRect(origin: .zero, size: size)
        let position = (restoredPosition ?? Self.defaultPosition(iconSize: size, visibleFrame: visibleFrame))
            .clamped(to: visibleFrame, iconSize: size)
        panel.setFrameOrigin(NSPoint(x: position.x, y: position.y))

        button.target = self
        button.action = #selector(iconClicked)
        button.onDragEnd = { [weak self] in self?.persistCurrentPosition() }
    }

    /// The historical hardcoded bottom-right-corner placement, kept as the
    /// fallback for a first run (or a corrupt/missing position file) --
    /// see `IconPositionStore`'s doc comment on why that fallback lives
    /// here rather than in the store itself.
    private static func defaultPosition(iconSize: NSSize, visibleFrame: NSRect) -> IconPosition {
        IconPosition(x: visibleFrame.maxX - iconSize.width - 24, y: visibleFrame.minY + 24)
    }

    /// Persists the panel's current frame origin whenever a drag ends
    /// (`DraggableIconButton.onDragEnd`) -- the mechanism behind this
    /// ticket's "dragged position persists across restarts" acceptance
    /// criterion. Deliberately saves the exact position the user dragged
    /// to, unclamped: clamping only applies to a position *restored* from
    /// a possibly-stale screen arrangement (see `init`), not to a position
    /// the user just placed under the current one.
    private func persistCurrentPosition() {
        let origin = panel.frame.origin
        let position = IconPosition(x: origin.x, y: origin.y)
        do {
            try IconPositionStore.save(position, to: IconPositionStore.defaultPath)
        } catch {
            print("kibitz: could not save the floating icon's position: \(error)")
        }
    }

    /// Orders the icon on screen.
    func show() {
        panel.orderFrontRegardless()
    }

    /// Clicking the floating icon pops up a Settings/Quit menu.
    @objc private func iconClicked() {
        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "Quit kibitz", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }

    /// Opens the settings panel (ticket #13's "reachable from the floating
    /// icon" acceptance criterion), creating it on first use.
    @objc private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(sharedSettings: sharedSettings)
        }
        settingsWindowController?.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    /// Refreshes immediately, then keeps refreshing every `interval` seconds.
    /// Polling (rather than NSWorkspace focus-change notifications) is
    /// acceptable for this ticket; event-driven updates are a future
    /// refinement, not required here.
    func startPolling(interval: TimeInterval = 1.5) {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    private func refresh() {
        guard let focus = FocusDetection.currentFocus() else { return }
        let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
        let state = IconState.from(decision: decision, focus: focus)
        guard state != lastAppliedState else { return }
        apply(state)
        lastAppliedState = state
    }

    /// Renders an `IconState` onto the real floating icon's button -- the
    /// one piece of this file that isn't covered by `IconStateTests`,
    /// since it touches `NSButton` directly.
    private func apply(_ state: IconState) {
        switch state {
        case .allowed(let identityLabel):
            button.image = NSImage(systemSymbolName: "checkmark.shield.fill", accessibilityDescription: "Allowed")
            button.image?.isTemplate = false
            button.contentTintColor = .systemGreen
            button.toolTip = "kibitz: allowed — \(identityLabel)"
        case .blocked:
            button.image = NSImage(systemSymbolName: "xmark.shield.fill", accessibilityDescription: "Blocked")
            button.image?.isTemplate = false
            button.contentTintColor = .systemRed
            button.toolTip = "kibitz: blocked"
        }
    }
}
