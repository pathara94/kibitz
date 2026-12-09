import AppKit
import Foundation
import KibitzAllowlist
import KibitzFocus
import KibitzSettings

/// The floating icon status indicator (ticket #6): a persistent menu-bar
/// presence that reflects the capture gate's most recent decision in real
/// time. Polls the focused app/site on a short timer via the shared
/// `KibitzFocus.FocusDetection` (NSWorkspace + AppleScript, ADR 0003, also
/// used by `kibitz-gate-check`), runs it through the same pure
/// `AllowlistMatch`/`IconState` seam the tests exercise, and updates the
/// status item accordingly — entirely Shell-local, no Brain round-trip.
/// Unlike `kibitz-gate-check`'s one-shot CLI, this target keeps an
/// NSApplication run loop alive so the icon stays visible and current
/// between updates.

/// Owns the `NSStatusItem` and the polling timer that keeps it current.
@MainActor
final class MenuBarController {
    private let statusItem: NSStatusItem
    private let allowlist: [AllowlistEntry]
    private var timer: Timer?
    private var lastAppliedState: IconState?

    /// The settings panel (ticket #13), reachable from this menu's
    /// "Settings…" item -- constructed lazily on first open and kept
    /// alive afterward rather than rebuilt every time, so its window
    /// controller (and its NSWindow) aren't torn down and recreated on
    /// every click.
    private var settingsWindowController: SettingsWindowController?

    init(allowlist: [AllowlistEntry]) {
        self.allowlist = allowlist
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(
            NSMenuItem(title: "Quit kibitz-menubar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        )
        statusItem.menu = menu
    }

    /// Opens the settings panel (ticket #13's "reachable from the floating
    /// icon" acceptance criterion), creating it on first use.
    @objc private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        settingsWindowController?.show()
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
        // Skip re-rendering the status item when the state hasn't changed
        // since the last poll — avoids rebuilding the image/tint/tooltip on
        // every tick while the same allowed/blocked focus stays in place.
        guard state != lastAppliedState else { return }
        apply(state)
        lastAppliedState = state
    }

    /// Renders an `IconState` onto the real status item — the one piece of
    /// this file that isn't covered by `IconStateTests`, since it touches
    /// `NSStatusItem` directly. The allowed/blocked symbols, tint, and
    /// tooltip text are the only visible-distinctness decisions made here;
    /// the state/label content itself comes from the tested `IconState` seam.
    private func apply(_ state: IconState) {
        guard let button = statusItem.button else { return }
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
    private var controller: MenuBarController?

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

        controller = MenuBarController(allowlist: allowlist)
        controller?.startPolling()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
