import AppKit
import KibitzAllowlist
import KibitzFocus
import KibitzIcon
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

    /// The icon's fixed on-screen size -- also the canvas size
    /// `FoxIconRenderer` draws into, so the fox always exactly fills it.
    private let iconSize: NSSize

    /// Ticket #22: the fox's idle-loop/reaction state machine (KibitzIcon,
    /// pure and unit-tested) and the `Timer` that drives it every frame --
    /// a separate, faster-ticking timer from `timer` above (which only
    /// polls focus every 1.5s), since the idle animation must keep running
    /// continuously regardless of how often the allowed/blocked state
    /// itself actually changes.
    private let animationState = IconAnimationState()
    private var animationTimer: Timer?
    private let animationStartReference = Date()
    private var currentBadge: IconCategory = .blocked

    /// The settings panel (ticket #13), reachable by clicking the floating
    /// icon -- constructed lazily on first open and kept alive afterward
    /// rather than rebuilt every time, so its window controller (and its
    /// NSWindow) aren't torn down and recreated on every click.
    private var settingsWindowController: SettingsWindowController?

    init(allowlist: [AllowlistEntry], sharedSettings: SharedSettings) {
        self.allowlist = allowlist
        self.sharedSettings = sharedSettings

        let size = NSSize(width: 44, height: 44)
        self.iconSize = size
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

    /// Orders the icon on screen, and starts the fox's continuous idle
    /// animation (ticket #22) -- it keeps running for as long as the
    /// icon is visible, independent of `startPolling`'s focus checks.
    func show() {
        panel.orderFrontRegardless()
        startIconAnimation()
    }

    /// The icon's current on-screen frame (ticket #21) -- read live, not
    /// cached, since the icon is draggable (#14) and can move at any
    /// time; `~/.kibitz/icon-position.json` is only written on drag-end,
    /// so it's not a reliable live source the way reading the real panel
    /// directly is (per this ticket's own notes).
    var currentFrame: CGRect {
        panel.frame
    }

    /// Whether the icon's current state is `allowed` (ticket #28) --
    /// read live by `CountdownController` to decide whether the glance
    /// countdown should be visible at all: showing a countdown to a
    /// glance that's just going to be silently skipped while blocked
    /// would be misleading.
    var isAllowed: Bool {
        currentBadge == .allowed
    }

    /// Ticks the fox's animation state at ~30fps and re-renders the
    /// button's image. A separate, faster timer from the focus-polling
    /// one in `startPolling`, since the idle loop (blink/wag/bob) must
    /// keep animating continuously even while nothing about the
    /// allowed/blocked state has changed.
    private func startIconAnimation() {
        guard animationTimer == nil else { return }
        renderIcon()
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.renderIcon()
            }
        }
    }

    /// Renders `animationState`'s pose at the current elapsed time onto
    /// the button -- the one piece of ticket #22 that isn't covered by
    /// `KibitzIconTests`, since it touches `NSButton`/`NSImage` directly
    /// (see `FoxIconRenderer`'s doc comment for the same precedent).
    private func renderIcon() {
        let elapsed = Date().timeIntervalSince(animationStartReference)
        let pose = animationState.pose(atTime: elapsed)
        button.image = FoxIconRenderer.image(size: iconSize, pose: pose, badge: currentBadge)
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

    /// Applies an `IconState` to the real floating icon: updates the
    /// tooltip, and feeds the allowed/blocked category into
    /// `animationState` (KibitzIcon's pure, unit-tested state machine)
    /// so it can kick off a one-shot reaction on a category change --
    /// the detection logic here only needs to signal that a transition
    /// happened, per ticket #22's brief, not know anything about
    /// animation internals. The fox's own coloring never changes with
    /// `state`; only `currentBadge` (and so the small badge
    /// `FoxIconRenderer` draws) does. Partly covered by `IconStateTests`
    /// (the pure `IconState`/category mapping); the actual
    /// `NSButton`/tooltip update isn't, since it touches `NSButton`
    /// directly (see `FoxIconRenderer`'s doc comment for the same
    /// precedent elsewhere).
    private func apply(_ state: IconState) {
        let category = Self.category(for: state)
        animationState.updateCategory(category, atTime: Date().timeIntervalSince(animationStartReference))
        currentBadge = category

        switch state {
        case .allowed(let identityLabel):
            button.toolTip = "kibitz: allowed — \(identityLabel)"
        case .blocked:
            button.toolTip = "kibitz: blocked"
        }

        // Re-render immediately so the badge/tooltip change (and any
        // reaction it just triggered) shows up without waiting for the
        // next animation tick.
        renderIcon()
    }

    private static func category(for state: IconState) -> IconCategory {
        switch state {
        case .allowed: return .allowed
        case .blocked: return .blocked
        }
    }
}
