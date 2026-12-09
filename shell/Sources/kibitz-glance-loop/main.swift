import AppKit
import AVFoundation
import Foundation

import KibitzAllowlist
import KibitzChat
import KibitzFocus
import KibitzGlance
import KibitzIPC
import KibitzSettings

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
///    #8's seam 3), the real `ChatBubblePanel` it drives, and (ticket #9)
///    the real `Speaker` that reads the same decided message aloud.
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
/// ticket #8. As of ticket #13, these are only the fallback values used
/// before the first settings read -- `GlanceScheduler.scheduleNext()`
/// re-reads `Settings` on every cycle and uses its interval bounds
/// instead, so a change made in `kibitz-menubar`'s settings panel takes
/// effect without restarting this process.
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

// MARK: - Speaker (thin AVSpeechSynthesizer glue over KibitzChat's pure seam)

/// Reads a decided `ChatBubbleMessage` aloud via the native macOS TTS voice
/// (ticket #9). The text spoken is whatever `SpeechUtteranceContent.decide`
/// (the pure seam in `KibitzChat/SpeechUtterance.swift`) returns for the
/// same decided message `ChatBubblePanel.show` is given -- display and
/// speech both derive from one shared source, per the ticket's "spoken
/// audio and chat-bubble text match" acceptance criterion.
///
/// Design choice (ticket #9): `ChatBubbleState.apply` (ticket #8) already
/// enforces "replace, never queue" for the *display* -- at most one message
/// is ever current. Speech mirrors that rather than relying on
/// `AVSpeechSynthesizer`'s own default queuing behavior: `speak` below
/// calls `stopSpeaking(at: .immediate)` before enqueuing the new utterance,
/// so a rapid run of outcomes never leaves speech lagging behind a
/// since-replaced chat bubble, nor overlapping/garbling two utterances at
/// once (the ticket's "don't overlap or garble" criterion) -- consistent
/// with the display's own "only one message at a time" semantics rather
/// than diverging from them.
///
/// Thin, untested OS/hardware glue around that pure seam, consistent with
/// kibitz-v0-spec.md's Shell seam ("Real ... TTS/STT playback are treated
/// as thin, untested OS glue") and this project's precedent
/// (`kibitz-voice-input/main.swift`'s real `AVAudioEngine`/`SFSpeechRecognizer`
/// use).
@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    /// Speaks `message`'s text aloud, interrupting any utterance already in
    /// progress so speech never overlaps or falls behind the chat bubble.
    func speak(_ message: ChatBubbleMessage) {
        let text = SpeechUtteranceContent.decide(from: message)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: nil) // system default voice, per v0 scope
        synthesizer.speak(utterance)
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
    private let settingsPath: String
    private var timer: Timer?

    /// Detects a changed `cooldown_duration_seconds` across polls (ticket
    /// #13), so this doesn't send a redundant `settings_update` every
    /// single cycle -- only committed once `sendSettingsUpdateIfChanged`'s
    /// send actually succeeds, so a failed send (Brain unreachable) is
    /// retried on the next cycle rather than given up on. Shared seam
    /// (`KibitzSettings.ChangeDetector`) rather than an ad hoc `Double?`,
    /// since this is the same "poll settings, act on a changed field"
    /// shape `kibitz-voice-input`'s `MicActivationController` also needs
    /// for mode changes -- that site keeps its own `mode` property
    /// instead of this type, though, since there `mode` is simultaneously
    /// the dispatch state the controller needs regardless of change
    /// detection, not a value kept only to detect a change.
    private var cooldownDurationChangeDetector = ChangeDetector<Double>()

    init(connection: NDJSONConnection, allowlist: [AllowlistEntry], settingsPath: String = SettingsStore.defaultPath) {
        self.connection = connection
        self.allowlist = allowlist
        self.settingsPath = settingsPath
    }

    func start() {
        scheduleNext()
    }

    /// Re-reads `Settings` before computing the next interval (ticket #13)
    /// rather than only ever reading the hardcoded `glanceIntervalMin/
    /// MaxSeconds` constants, so a change made in `kibitz-menubar`'s
    /// settings panel to the glance-interval bounds takes effect on the
    /// very next cycle without restarting this process. Also forwards a
    /// changed cooldown duration to the Brain as a `settings_update`
    /// message over the already-open connection -- the Brain, not this
    /// process, owns Cooldown state (see this ticket's report).
    private func scheduleNext() {
        // `SettingsStore.load` always returns sane, min<=max, positive
        // bounds (`Settings.sanitized()` normalizes a hand-edited file
        // that violates that before this ever sees it) -- `Double.random(
        // in:)` below relies on that guarantee rather than re-deriving it
        // here too.
        let settings = SettingsStore.load(from: settingsPath)
        sendSettingsUpdateIfChanged(settings)

        let interval = Double.random(in: settings.glanceIntervalMinSeconds...settings.glanceIntervalMaxSeconds)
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

    private func sendSettingsUpdateIfChanged(_ settings: Settings) {
        guard cooldownDurationChangeDetector.hasChanged(to: settings.cooldownDurationSeconds) else { return }
        do {
            try connection.send(SettingsUpdateMessage.build(cooldownDurationSeconds: settings.cooldownDurationSeconds))
            cooldownDurationChangeDetector.commit(settings.cooldownDurationSeconds)
            print("kibitz-glance-loop: sent settings_update (cooldown_duration_seconds=\(settings.cooldownDurationSeconds)) to Brain")
        } catch {
            // Per kibitz-v0-spec.md's Cadence defaults bullet: if the
            // Brain is unreachable, the message is dropped silently, no
            // retry/user-facing feedback -- deliberately not committed, so
            // the next cycle tries again naturally rather than giving up
            // on this value forever.
            print("kibitz-glance-loop: failed to send settings_update: \(error)")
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
/// (back on the main actor) the real `ChatBubblePanel` and (ticket #9) the
/// real `Speaker`, from that same decided message. Any other message type
/// is ignored, per ticket #8's scope (a future type, e.g. `provider_status`,
/// may get its own handling later).
final class ReplyListener {
    private let connection: NDJSONConnection
    private let chatState: ChatBubbleState
    private let panel: ChatBubblePanel
    private let speaker: Speaker

    init(connection: NDJSONConnection, chatState: ChatBubbleState, panel: ChatBubblePanel, speaker: Speaker) {
        self.connection = connection
        self.chatState = chatState
        self.panel = panel
        self.speaker = speaker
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
            let speaker = self.speaker
            Task { @MainActor in
                panel.show(decided)
                speaker.speak(decided)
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
    private var speaker: Speaker?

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
        let speaker = Speaker()
        self.speaker = speaker

        let listener = ReplyListener(connection: connection, chatState: chatState, panel: panel, speaker: speaker)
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
