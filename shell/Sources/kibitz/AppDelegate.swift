import AppKit
import AVFoundation
import Foundation
import KibitzAllowlist
import KibitzChat
import KibitzIPC
import KibitzSettings
import KibitzVoice
import Speech

/// The unified kibitz Shell app (ticket #16): one process providing every
/// behavior previously split across three separate executables --
/// `kibitz-menubar` (floating icon + Settings), `kibitz-glance-loop`
/// (capture -> judge -> speak -> chat bubble), and `kibitz-voice-input`
/// (Fn-key detection + STT -> voice reply). One Brain connection is shared
/// by the glance scheduler (sends `glance`/`settings_update`, receives
/// `speak` on a dedicated background thread) and the voice session (sends
/// `user_reply`) -- safe now that `NDJSONConnection.send` is internally
/// locked (ticket #16's first fix; see `KibitzIPC/NDJSONConnection.swift`).
/// One `SharedSettings` is the in-process source of truth every component
/// reads/subscribes to, replacing each old executable's own independent
/// poll of `~/.kibitz/settings.json`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var floatingIcon: FloatingIconController?
    private var scheduler: GlanceScheduler?
    private var listener: ReplyListener?
    private var chatBubblePanel: ChatBubblePanel?
    private var speaker: Speaker?
    private var countdownLabelPanel: CountdownLabelPanel?
    private var countdownController: CountdownController?
    private var voiceSession: VoiceSession?
    private var micController: MicActivationController?
    private var fnKeyEventTap: FnKeyEventTap?
    private var sharedSettings: SharedSettings?
    /// Shared between `Speaker` and `VoiceSession` (ticket #23): the one
    /// coordination point so kibitz's own TTS output is never transcribed
    /// and sent back as a live-mic `user_reply`. Created once, up front,
    /// since `setUpGlanceLoop` (which builds `Speaker`) and
    /// `setUpVoiceInput` (which builds `VoiceSession`) are otherwise
    /// independent setup paths with nothing else in common.
    private let speakingActivity = SpeakingActivity()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaultAllowlistPath = NSHomeDirectory() + "/.kibitz/allowlist.yaml"
        let allowlistPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultAllowlistPath
        let socketPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : Client.defaultSocketPath

        guard let yaml = try? String(contentsOfFile: allowlistPath, encoding: .utf8) else {
            print("kibitz: could not read allowlist at \(allowlistPath)")
            NSApp.terminate(nil)
            return
        }
        guard let allowlist = try? AllowlistParser.parse(yaml) else {
            print("kibitz: could not parse allowlist at \(allowlistPath)")
            NSApp.terminate(nil)
            return
        }

        let sharedSettings = SharedSettings()
        self.sharedSettings = sharedSettings

        // The floating icon has no Brain dependency (ticket #6's "no Brain
        // round-trip" requirement) -- set it up unconditionally, before
        // attempting to reach the Brain, so it still works (and the app
        // doesn't just exit) if the Brain isn't running yet, e.g. during
        // initial setup before `GEMINI_API_KEY` is configured.
        setUpFloatingIcon(allowlist: allowlist, sharedSettings: sharedSettings)

        print("kibitz: connecting to Brain at \(socketPath)")
        guard let connection = Client.connectWithRetry(path: socketPath) else {
            print("kibitz: could not reach Brain at \(socketPath) -- the floating icon still works, but glancing and voice replies are disabled until the Brain is reachable (relaunch once it is)")
            return
        }
        print("kibitz: connected to Brain")

        setUpGlanceLoop(connection: connection, allowlist: allowlist, sharedSettings: sharedSettings)
        setUpVoiceInput(connection: connection, allowlist: allowlist, sharedSettings: sharedSettings)

        print("kibitz: watching focus, glancing per the configured cadence while an allowlisted context is focused")
    }

    private func setUpFloatingIcon(allowlist: [AllowlistEntry], sharedSettings: SharedSettings) {
        let floatingIcon = FloatingIconController(allowlist: allowlist, sharedSettings: sharedSettings)
        floatingIcon.show()
        floatingIcon.startPolling()
        self.floatingIcon = floatingIcon
    }

    private func setUpGlanceLoop(connection: NDJSONConnection, allowlist: [AllowlistEntry], sharedSettings: SharedSettings) {
        let chatState = ChatBubbleState()
        // Ticket #21: `floatingIcon` is already set by `setUpFloatingIcon`,
        // which always runs first (see `applicationDidFinishLaunching`) --
        // read live on each show, not captured once here, since the icon
        // is draggable (#14) and can move after this closure is created.
        let panel = ChatBubblePanel(iconFrameProvider: { [weak self] in self?.floatingIcon?.currentFrame ?? .zero })
        chatBubblePanel = panel
        let speaker = Speaker(speakingActivity: speakingActivity)
        self.speaker = speaker

        let scheduler = GlanceScheduler(connection: connection, allowlist: allowlist, sharedSettings: sharedSettings)
        self.scheduler = scheduler

        // Ticket #28: the visible countdown label beside the floating
        // icon. Needs `scheduler` (for the glance half) and `sharedSettings`
        // (to recompute the Cooldown half live), so it's built after both
        // exist but before `listener`, which needs to forward
        // `cooldown_started`/`cooldown_ended` into it.
        let countdownLabelPanel = CountdownLabelPanel(iconFrameProvider: { [weak self] in self?.floatingIcon?.currentFrame ?? .zero })
        self.countdownLabelPanel = countdownLabelPanel
        let countdownController = CountdownController(
            labelPanel: countdownLabelPanel,
            glanceScheduler: scheduler,
            sharedSettings: sharedSettings,
            isAllowedProvider: { [weak self] in self?.floatingIcon?.isAllowed ?? false }
        )
        self.countdownController = countdownController
        countdownController.start()

        let listener = ReplyListener(
            connection: connection,
            chatState: chatState,
            panel: panel,
            speaker: speaker,
            onCooldownStatus: { [weak countdownController] status in
                countdownController?.handle(status)
            }
        )
        listener.start()
        self.listener = listener

        scheduler.start()
    }

    private func setUpVoiceInput(connection: NDJSONConnection, allowlist: [AllowlistEntry], sharedSettings: SharedSettings) {
        let voiceSession = VoiceSession(connection: connection, speakingActivity: speakingActivity, allowlist: allowlist)
        self.voiceSession = voiceSession

        let micController = MicActivationController(
            voiceSession: voiceSession,
            initialMode: sharedSettings.current.micActivationMode
        )
        self.micController = micController
        // Ticket #23: `VoiceSession` needs to know whether live-mic mode is
        // currently selected to scope self-echo suppression to it --
        // mirrors how `voiceSession.onFinished` is wired from inside
        // `MicActivationController.init`, just from this side since
        // `voiceSession` has no reference back to `micController`.
        voiceSession.isLiveMicMode = { [weak micController] in micController?.mode == .liveMic }
        // Ticket #24: routes the live, in-progress transcript into the
        // same chat bubble `setUpGlanceLoop` already built (it always
        // runs first, per `applicationDidFinishLaunching`'s call order,
        // so `chatBubblePanel` is already set by the time this runs).
        // Fires on whatever thread the Speech framework's completion
        // closure happens to use, hence the hop to the main actor here.
        voiceSession.onLiveTranscriptUpdate = { [weak self] transcript in
            Task { @MainActor in
                self?.chatBubblePanel?.showLiveTranscript(transcript)
            }
        }
        // Ticket #16: pushed immediately on every Settings change, rather
        // than `kibitz-voice-input`'s old `settingsPollTimer`.
        sharedSettings.subscribe { [weak micController] newSettings in
            micController?.setMode(newSettings.micActivationMode)
        }

        // Per kibitz-v0-spec.md's "OS permission dependency" risk: fail
        // closed (no hotkey interception, no mic recording) rather than
        // degrading silently if a permission is missing.
        guard AXIsProcessTrusted() else {
            print("""
            kibitz: missing Accessibility permission, required for the \
            double-tap-Fn CGEventTap. Grant it in System Settings -> Privacy & \
            Security -> Accessibility, then relaunch.
            """)
            // Ticket #27: the print above is the only sign of this during
            // real use -- nobody watches the terminal while actually using
            // kibitz, they're looking at the floating icon/chat bubble.
            // Surface it there too, so "voice input isn't working" has a
            // visible explanation instead of only a silent, permanently-
            // disabled `FnKeyEventTap` for the rest of this session.
            chatBubblePanel?.showStartupWarning(VoiceInputStartupWarning.text)
            return
        }

        SFSpeechRecognizer.requestAuthorization { status in
            if status != .authorized {
                print("kibitz: Speech Recognition permission not granted (status: \(status.rawValue)); voice replies will fail to transcribe until it is.")
            }
        }

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                if !granted {
                    print("kibitz: microphone permission denied; voice replies will fail to record until it is granted.")
                }
            }
        default:
            print("kibitz: microphone permission not granted; grant it in System Settings -> Privacy & Security -> Microphone.")
        }

        let eventTap = FnKeyEventTap()
        if eventTap.start(controller: micController) {
            fnKeyEventTap = eventTap
            print("kibitz: watching for Fn key activity; mic-activation mode: \(micController.mode)")
        } else {
            print("kibitz: could not create the Fn-key CGEventTap (check Accessibility permission)")
            // Ticket #27: same rationale as the `AXIsProcessTrusted` guard
            // above -- `start` can still fail here even when that check
            // passed (e.g. a TCC grant invalidated by a code-signature
            // change since, per #20's note on `bin/kibitz` rebuilding the
            // binary on every launch), so this path needs the same visible
            // surfacing, not just the print.
            chatBubblePanel?.showStartupWarning(VoiceInputStartupWarning.text)
        }
    }
}
