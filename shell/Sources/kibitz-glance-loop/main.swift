import AppKit
import Foundation

import KibitzAllowlist
import KibitzChat
import KibitzFocus
import KibitzGlance
import KibitzIPC

/// kibitz-glance-loop (ticket #8): the first fully-wired, text-only Shell
/// process tying the real Brain (JudgeLoop + GeminiFlashProvider) to a
/// persistent floating chat bubble. Structurally modeled on
/// `kibitz-menubar` (ticket #6) -- an `NSApplication`-hosted process with a
/// polling `Timer` -- rather than `kibitz-glance-check`'s one-shot CLI.
///
/// Two concurrent flows share one `NDJSONConnection`, safely, because
/// `.send()` and `.receive()` touch disjoint connection state (see
/// `KibitzIPC/NDJSONConnection.swift`):
///  - `GlanceScheduler` (below) fires on a randomized ~2-8 minute interval
///    (per kibitz-v0-spec.md's Cadence defaults), evaluates the allowlist
///    gate, and on `.allowed` captures + sends a `glance` message -- only
///    ever calling `.send()`, and only from the main thread (it's
///    `@MainActor`, which also keeps every `Timer` it schedules on the main
///    run loop, where `Timer` requires to ever fire).
///  - `ReplyListener` (below) runs a dedicated background `Thread` doing a
///    blocking read loop, only ever calling `.receive()`, and on a `speak`
///    message updates the shared `ChatBubbleState` (`KibitzChat`, ticket
///    #8's seam 3) and the real `ChatBubblePanel` it drives.
///
/// A `silence` outcome never produces a `speak` message at all (the Brain's
/// `JudgeLoop.on_glance` already guarantees this), and Cooldown is enforced
/// entirely on the Brain side too -- this file adds no Shell-side cooldown
/// tracking of its own, per ticket #8's explicit scope.

// MARK: - Configuration

/// Per kibitz-v0-spec.md's Cadence defaults ("glance interval randomized
/// ~2-8 minutes while an allowlisted context is focused"); mirrors
/// `brain/src/kibitz_brain/orchestrator.py`'s
/// `GLANCE_INTERVAL_MIN/MAX_SECONDS`. Exact timing isn't under test, per
/// ticket #8.
let glanceIntervalMinSeconds: TimeInterval = 120
let glanceIntervalMaxSeconds: TimeInterval = 480

// MARK: - Chat bubble panel (thin NSPanel glue over KibitzChat's pure state)

/// A minimal floating, borderless, always-on-top panel showing the chat
/// bubble's current message. `show` always *replaces* the label's text in
/// place rather than adding a new label/window, so the panel itself never
/// introduces a backlog even though it's driven by `ChatBubbleState`, which
/// already guarantees there is only ever one current message to show.
/// Thin, untested OS/UI glue, consistent with this project's precedent
/// (`kibitz-menubar`'s `NSStatusItem` rendering is the same kind of thing).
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

// MARK: - Glance scheduler (Timer-driven capture + send)

/// Fires on a randomized interval, detects focus, evaluates the allowlist
/// gate, and on `.allowed` captures + sends one `glance` message. The timer
/// keeps firing on its randomized interval regardless of focus state, per
/// kibitz-v0-spec.md's Capture gate bullet -- a non-allowlisted focus just
/// means this cycle captures nothing, not a paused timer.
@MainActor
final class GlanceScheduler {
    private let connection: NDJSONConnection
    private let allowlist: [AllowlistEntry]
    private var timer: Timer?

    init(connection: NDJSONConnection, allowlist: [AllowlistEntry]) {
        self.connection = connection
        self.allowlist = allowlist
    }

    func start() {
        scheduleNext()
    }

    private func scheduleNext() {
        let interval = Double.random(in: glanceIntervalMinSeconds...glanceIntervalMaxSeconds)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            // Timer's closure isn't statically known to the compiler to run
            // on the main actor (even though it always does here, since
            // this timer is only ever scheduled from `@MainActor` code), so
            // hop through a `Task` rather than calling `fire()` directly.
            Task { @MainActor in
                self?.fire()
            }
        }
    }

    /// Runs one capture+send cycle, then schedules the next one -- the next
    /// `Timer` is deliberately not scheduled until this cycle (including
    /// its `connection.send()` call, if any) has fully finished, so this
    /// scheduler's sends never overlap each other even though each one
    /// involves an `await`.
    private func fire() {
        Task { @MainActor in
            await self.performGlance()
            self.scheduleNext()
        }
    }

    private func performGlance() async {
        guard let (focus, bundleID) = FocusDetection.currentFocusWithBundleID() else { return }
        let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
        guard CaptureGate.shouldCapture(for: decision) else { return }

        do {
            let imageData = try await WindowCapture.captureFocusedWindowPNG(bundleID: bundleID)
            let message = GlanceMessage.build(focus: focus, imageData: imageData)
            try connection.send(message)
            print("kibitz-glance-loop: sent glance (\(imageData.count) bytes) to Brain")
        } catch {
            print("kibitz-glance-loop: glance capture/send failed: \(error)")
        }
    }
}

// MARK: - Reply listener (dedicated background read-loop thread)

/// Runs a blocking `connection.receive()` loop on a dedicated background
/// thread -- the only thread that ever calls `.receive()` on this
/// connection -- and on a `speak` message, updates `ChatBubbleState` and
/// (back on the main actor) the real `ChatBubblePanel`. Any other message
/// type is ignored, per ticket #8's scope (a future type, e.g.
/// `provider_status`, may get its own handling later).
final class ReplyListener {
    private let connection: NDJSONConnection
    private let chatState: ChatBubbleState
    private let panel: ChatBubblePanel

    init(connection: NDJSONConnection, chatState: ChatBubbleState, panel: ChatBubblePanel) {
        self.connection = connection
        self.chatState = chatState
        self.panel = panel
    }

    func start() {
        let thread = Thread { [weak self] in
            self?.runLoop()
        }
        thread.name = "kibitz-glance-loop.reply-listener"
        thread.start()
    }

    private func runLoop() {
        while true {
            let message: [String: Any]
            do {
                message = try connection.receive()
            } catch {
                print("kibitz-glance-loop: Brain connection closed: \(error)")
                return
            }
            // `apply` itself decides whether `message` is a well-formed
            // `speak` message; a `nil` result means "ignored, nothing to
            // show" (not a `speak` message, or a malformed one) -- there's
            // no need to call `ChatBubbleContent.decide` separately here.
            guard let decided = chatState.apply(message) else {
                continue
            }
            let panel = self.panel
            Task { @MainActor in
                panel.show(decided)
            }
        }
    }
}

// MARK: - Entry point

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var scheduler: GlanceScheduler?
    private var listener: ReplyListener?
    private var panel: ChatBubblePanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaultAllowlistPath = NSHomeDirectory() + "/.kibitz/allowlist.yaml"
        let allowlistPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultAllowlistPath
        let socketPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : Client.defaultSocketPath

        guard let yaml = try? String(contentsOfFile: allowlistPath, encoding: .utf8) else {
            print("kibitz-glance-loop: could not read allowlist at \(allowlistPath)")
            NSApp.terminate(nil)
            return
        }
        guard let allowlist = try? AllowlistParser.parse(yaml) else {
            print("kibitz-glance-loop: could not parse allowlist at \(allowlistPath)")
            NSApp.terminate(nil)
            return
        }

        print("kibitz-glance-loop: connecting to Brain at \(socketPath)")
        guard let connection = Client.connectWithRetry(path: socketPath) else {
            print("kibitz-glance-loop: could not reach Brain at \(socketPath)")
            NSApp.terminate(nil)
            return
        }
        print("kibitz-glance-loop: connected to Brain")

        let chatState = ChatBubbleState()
        let panel = ChatBubblePanel()
        self.panel = panel

        let listener = ReplyListener(connection: connection, chatState: chatState, panel: panel)
        listener.start()
        self.listener = listener

        let scheduler = GlanceScheduler(connection: connection, allowlist: allowlist)
        scheduler.start()
        self.scheduler = scheduler

        print(
            "kibitz-glance-loop: watching focus, glancing every ~\(Int(glanceIntervalMinSeconds))-"
                + "\(Int(glanceIntervalMaxSeconds))s while an allowlisted context is focused"
        )
    }
}

// A bare SPM executable (no .app bundle) has no WindowServer connection by
// default; both ScreenCaptureKit (see KibitzGlance.WindowCapture) and a
// real NSPanel need one. `NSApplication.shared` plus `.run()` below
// provides it, same as `kibitz-menubar`.
let app = NSApplication.shared
app.setActivationPolicy(.accessory) // floating bubble only, no Dock icon
// Top-level `main.swift` code runs on the main thread (process startup,
// before anything else), but isn't itself `@MainActor`-isolated as far as
// the compiler's static checking is concerned; `assumeIsolated` asserts
// what's already true at runtime so `AppDelegate`'s `@MainActor` init can
// be called here.
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
