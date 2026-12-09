import AppKit
import Foundation
import KibitzAllowlist
import KibitzFocus
import KibitzSettings

/// The floating icon status indicator (ticket #6; revised to match
/// kibitz-v0-spec.md's actual "floating icon" wording -- a small icon that
/// floats on top of the desktop, like `kibitz-glance-loop`'s
/// `ChatBubblePanel`, not an `NSStatusItem` tucked into the system menu
/// bar). Polls the focused app/site on a short timer via the shared
/// `KibitzFocus.FocusDetection` (NSWorkspace + AppleScript, ADR 0003, also
/// used by `kibitz-gate-check`), runs it through the same pure
/// `AllowlistMatch`/`IconState` seam the tests exercise, and updates the
/// icon accordingly — entirely Shell-local, no Brain round-trip. Unlike
/// `kibitz-gate-check`'s one-shot CLI, this target keeps an NSApplication
/// run loop alive so the icon stays visible and current between updates.

/// Owns the floating icon panel and the polling timer that keeps it current.
@MainActor
final class FloatingIconController {
    private let panel: NSPanel
    private let button: NSButton
    private let allowlist: [AllowlistEntry]
    private var timer: Timer?
    private var lastAppliedState: IconState?

    /// The settings panel (ticket #13), reachable by clicking the floating
    /// icon -- constructed lazily on first open and kept alive afterward
    /// rather than rebuilt every time, so its window controller (and its
    /// NSWindow) aren't torn down and recreated on every click.
    private var settingsWindowController: SettingsWindowController?

    init(allowlist: [AllowlistEntry]) {
        self.allowlist = allowlist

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

        button = NSButton(frame: NSRect(origin: .zero, size: size))
        button.isBordered = false
        button.imageScaling = .scaleProportionallyUpOrDown
        panel.contentView?.addSubview(button)

        // Bottom-right corner: `kibitz-glance-loop`'s `ChatBubblePanel`
        // already claims the top-right corner (see that file), so this
        // avoids the two floating windows overlapping when both
        // processes run at once.
        if let screenFrame = NSScreen.main?.visibleFrame {
            let origin = NSPoint(x: screenFrame.maxX - size.width - 24, y: screenFrame.minY + 24)
            panel.setFrameOrigin(origin)
        }

        button.target = self
        button.action = #selector(iconClicked)
    }

    /// Orders the icon on screen. Named to mirror `ChatBubblePanel.show`.
    func show() {
        panel.orderFrontRegardless()
    }

    /// Clicking the floating icon pops up the same Settings/Quit menu the
    /// old menu-bar version exposed via its status item's attached menu --
    /// just triggered by a click on the icon itself instead.
    @objc private func iconClicked() {
        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "Quit kibitz-menubar", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }

    /// Opens the settings panel (ticket #13's "reachable from the floating
    /// icon" acceptance criterion), creating it on first use.
    @objc private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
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
            // Timer's closure isn't statically known to the compiler to
            // run on the main actor (even though it always does here,
            // since this timer is only ever scheduled from `@MainActor`
            // code), so hop through a `Task` rather than calling
            // `refresh()` directly -- same pattern as
            // `kibitz-glance-loop`'s `GlanceScheduler`.
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    private func refresh() {
        guard let focus = FocusDetection.currentFocus() else { return }
        let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
        let state = IconState.from(decision: decision, focus: focus)
        // Skip re-rendering the icon when the state hasn't changed since
        // the last poll — avoids rebuilding the image/tint/tooltip on
        // every tick while the same allowed/blocked focus stays in place.
        guard state != lastAppliedState else { return }
        apply(state)
        lastAppliedState = state
    }

    /// Renders an `IconState` onto the real floating icon's button — the
    /// one piece of this file that isn't covered by `IconStateTests`,
    /// since it touches `NSButton` directly. The allowed/blocked symbols,
    /// tint, and tooltip text are the only visible-distinctness decisions
    /// made here; the state/label content itself comes from the tested
    /// `IconState` seam.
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: FloatingIconController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaultAllowlistPath = NSHomeDirectory() + "/.kibitz/allowlist.yaml"
        let allowlistPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultAllowlistPath

        guard let yaml = try? String(contentsOfFile: allowlistPath, encoding: .utf8) else {
            print("kibitz-menubar: could not read allowlist at \(allowlistPath)")
            NSApp.terminate(nil)
            return
        }

        guard let allowlist = try? AllowlistParser.parse(yaml) else {
            print("kibitz-menubar: could not parse allowlist at \(allowlistPath)")
            NSApp.terminate(nil)
            return
        }

        controller = FloatingIconController(allowlist: allowlist)
        controller?.show()
        controller?.startPolling()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // floating icon only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
