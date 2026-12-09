import ApplicationServices
import AVFoundation
import Foundation
import KibitzIPC
import KibitzSettings
import KibitzVoice
import Speech

/// OS glue for ticket #10 (push-to-talk voice input, double-tap Fn) and
/// ticket #13 (settings panel: cadence + mic-activation mode):
///
/// A `CGEventTap` watches `flagsChanged` events for keycode 63 (Fn) and
/// feeds them to whichever pure detector (`DoubleTapDetector` or
/// `LongPressDetector`, both unit-tested seams in `KibitzVoice`) matches
/// the currently-selected `Settings.micActivationMode` -- routed through
/// `MicActivationController`, below. Live-mic mode ignores the Fn key
/// entirely and keeps `VoiceSession` listening continuously instead. On a
/// completed activation, it starts recording via `AVAudioEngine` and
/// transcribing via `SFSpeechRecognizer`, prints the live transcript to
/// stdout, and on the final transcript sends it to the Brain as a
/// `user_reply` message over the existing `KibitzIPC` socket.
///
/// `MicActivationController` also polls the shared `~/.kibitz/settings.json`
/// (ticket #13's `SettingsStore`) on a short timer, so a mode switch made in
/// `kibitz-menubar`'s settings panel takes effect in this already-running
/// process without a restart -- the acceptance criterion this ticket is
/// built around.
///
/// Printing to stdout is a deliberate stand-in for "the chat bubble" named
/// in ticket #10's acceptance criteria — building the actual floating
/// chat-bubble UI is out of scope here; see
/// docs/design/kibitz-v0-spec.md's "floating chat bubble UI" concept and
/// that ticket's own report for why that UI itself isn't built by this
/// change.
///
/// This file is OS/hardware glue (real `CGEventTap`, real `Timer`, real
/// microphone, real Speech framework) and is intentionally not
/// unit-tested, consistent with kibitz-v0-spec.md's Shell seam ("Real
/// `ScreenCaptureKit`, AppleScript calls, `CGEventTap`, and TTS/STT
/// playback are treated as thin, untested OS glue") and this project's
/// established precedent (`kibitz-gate-check/main.swift`). The actual
/// hold-vs-release and tap-timing decisions it defers to are the tested
/// `KibitzVoice` seams.

// MARK: - Configuration

let socketPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : Client.defaultSocketPath

/// Fn's virtual keycode, per kibitz-v0-spec.md's Mic activation decision.
let fnKeyCode: Int64 = 63

/// Max gap between the first tap's key-up and the second tap's key-down
/// that still counts as a double-tap. Not independently tuned for this
/// ticket; 0.3s is a common double-click-style default.
let doubleTapMaxGap: TimeInterval = 0.3

/// How long Fn must be held down before it counts as a long-press rather
/// than an incidental tap. Not independently tuned; long enough to be a
/// deliberate hold, short enough not to feel unresponsive.
let longPressThreshold: TimeInterval = 0.6

/// How often this process re-reads `~/.kibitz/settings.json` to pick up a
/// mic-activation-mode change made in `kibitz-menubar`'s settings panel
/// without restarting (ticket #13). Polling, not a push notification --
/// consistent with this project's precedent (`kibitz-menubar`'s own
/// focus-polling `Timer`).
let settingsPollInterval: TimeInterval = 2.0
let settingsPath = SettingsStore.defaultPath

// MARK: - Brain connection

print("kibitz-voice-input: connecting to Brain at \(socketPath)")
guard let connection = Client.connectWithRetry(path: socketPath) else {
    print("kibitz-voice-input: could not reach Brain at \(socketPath)")
    exit(1)
}

// MARK: - Voice capture + transcription

/// Owns one listen-and-transcribe session: starts the audio engine and
/// Speech recognizer on `startListening()`, prints the live transcript as
/// it updates, and on a final result sends the transcript to the Brain and
/// tears down the audio session so a later double-tap can start a fresh one.
final class VoiceSession {
    private let connection: NDJSONConnection
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var isListening = false

    /// Called once a session that was actually listening has fully torn
    /// down (i.e. `finishListening` did real work, not a spurious call on
    /// an already-stopped session) -- set by `MicActivationController` so
    /// live-mic mode can immediately call `startListening()` again,
    /// looping for as long as that mode is selected (ticket #13).
    var onFinished: (() -> Void)?

    init(connection: NDJSONConnection) {
        self.connection = connection
    }

    /// Serializes every mutation of the state above. The CGEventTap callback
    /// (startListening) runs on the main run loop's thread, but
    /// SFSpeechRecognizer's completion closure (which calls finishListening)
    /// is not documented to run on any particular queue — without this,
    /// a double-tap arriving just as a result is delivered races two
    /// threads over the same AVAudioEngine tap/isListening state. (Code
    /// review caught this; see ticket #10's report for the exact scenario.)
    private let queue = DispatchQueue(label: "kibitz-voice-input.session")

    func startListening() {
        queue.sync {
            guard !isListening else {
                print("kibitz-voice-input: already listening, ignoring double-tap")
                return
            }
            guard let recognizer, recognizer.isAvailable else {
                print("kibitz-voice-input: Speech recognizer unavailable (check Speech Recognition permission / locale support)")
                return
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // Keep audio on-device rather than round-tripping through Apple's
            // servers, per kibitz-v0-spec.md's Voice I/O decision.
            request.requiresOnDeviceRecognition = true

            let inputNode = audioEngine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
                request.append(buffer)
            }

            audioEngine.prepare()
            do {
                try audioEngine.start()
            } catch {
                print("kibitz-voice-input: could not start audio engine: \(error)")
                inputNode.removeTap(onBus: 0)
                return
            }

            isListening = true
            recognitionRequest = request
            print("kibitz-voice-input: listening (mic active)")

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                guard let self else { return }
                if let result {
                    // Live transcript -> chat bubble stand-in (see file header).
                    print("kibitz-voice-input: transcript: \(result.bestTranscription.formattedString)")
                    if result.isFinal {
                        self.finishListening(finalTranscript: result.bestTranscription.formattedString)
                    }
                }
                if let error {
                    print("kibitz-voice-input: recognition ended: \(error)")
                    self.finishListening(finalTranscript: nil)
                }
            }
        }
    }

    private func finishListening(finalTranscript: String?) {
        // `didStop` distinguishes "this call actually tore a session down"
        // from a spurious call on an already-stopped session, so
        // `onFinished` (below, called outside the lock) only fires for the
        // former -- it's what drives live-mic's continuous restart loop,
        // and firing it spuriously would just be noisy (harmless, since
        // `startListening()` already no-ops when already listening, but
        // unnecessary).
        var didStop = false
        queue.sync {
            guard isListening else { return }
            didStop = true
            isListening = false

            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
            recognitionRequest?.endAudio()
            recognitionRequest = nil
            recognitionTask = nil
            print("kibitz-voice-input: stopped listening (mic inactive)")

            guard let finalTranscript, !finalTranscript.isEmpty else { return }

            let message = UserReplyMessage.build(transcript: finalTranscript)
            do {
                try connection.send(message)
                print("kibitz-voice-input: sent final transcript to Brain: \"\(finalTranscript)\"")
            } catch {
                print("kibitz-voice-input: failed to send transcript to Brain: \(error)")
            }
        }
        // Called outside `queue.sync`: `onFinished` (live-mic mode) calls
        // `startListening()`, which itself does `queue.sync` on this same
        // serial queue -- calling that from inside this closure, on the
        // same queue, would deadlock.
        if didStop {
            onFinished?()
        }
    }

    /// Force-stops an active session regardless of whether the Speech
    /// framework has detected a natural pause yet -- long-press Fn's
    /// "listening ends on key release" (kibitz-v0-spec.md's Mic activation
    /// decision) and a mode switch away from live-mic both need this,
    /// unlike double-tap/live-mic's own natural VAD-detected end. Signals
    /// end-of-audio to the recognizer, which asynchronously delivers a
    /// final result and tears the session down via the usual
    /// `finishListening` path -- no separate teardown here.
    func stopListening() {
        queue.sync {
            guard isListening else { return }
            recognitionRequest?.endAudio()
        }
    }
}

let voiceSession = VoiceSession(connection: connection)

// MARK: - Mic-activation strategy selection (ticket #13)

/// Owns which activation strategy -- double-tap Fn, long-press Fn, or
/// live-mic/VAD -- is currently wired to `voiceSession`, chosen from
/// `Settings.micActivationMode`, and switches between them at runtime when
/// `setMode` reports a change (driven by the settings-poll `Timer` below).
/// Tearing down the old strategy before installing the new one (cancelling
/// a pending long-press `Timer`, force-stopping an active live-mic
/// session) is what makes a mode switch take effect without restarting
/// this process -- the acceptance criterion this ticket is built around.
///
/// `DoubleTapDetector`/`LongPressDetector` are the tested, pure decision
/// seams in `KibitzVoice`; everything in this class besides constructing
/// and feeding them (the real `Timer` scheduling) is OS glue, same as the
/// rest of this file.
final class MicActivationController {
    private let voiceSession: VoiceSession
    private(set) var mode: MicActivationMode
    private var doubleTapDetector: DoubleTapDetector
    private var longPressDetector: LongPressDetector
    private var longPressTimer: Timer?

    init(voiceSession: VoiceSession, initialMode: MicActivationMode) {
        self.voiceSession = voiceSession
        self.mode = initialMode
        self.doubleTapDetector = DoubleTapDetector(maxGap: doubleTapMaxGap)
        self.longPressDetector = LongPressDetector(threshold: longPressThreshold)
        voiceSession.onFinished = { [weak self] in
            self?.handleSessionFinished()
        }
        activateCurrentMode()
    }

    /// Call whenever a settings poll finds a different mode than the one
    /// currently active. A no-op if `newMode` matches the current mode.
    func setMode(_ newMode: MicActivationMode) {
        guard newMode != mode else { return }
        print("kibitz-voice-input: mic-activation mode changed: \(mode) -> \(newMode)")
        teardownCurrentMode()
        mode = newMode
        activateCurrentMode()
    }

    /// Routes one Fn `flagsChanged` transition to whichever detector
    /// matches the current mode. A no-op in live-mic mode, which never
    /// needs the Fn key at all.
    func handleFnKeyEvent(_ event: KeyEvent) {
        switch mode {
        case .doubleTapFn:
            if doubleTapDetector.handle(event) {
                print("kibitz-voice-input: double-tap Fn detected")
                voiceSession.startListening()
            }
        case .longPressFn:
            switch event.kind {
            case .down:
                let deadline = longPressDetector.keyDown(at: event.timestamp)
                armLongPressTimer(deadline: deadline, keyDownTimestamp: event.timestamp)
            case .up:
                if longPressDetector.keyUp(at: event.timestamp) {
                    print("kibitz-voice-input: long-press Fn released, stopping")
                    voiceSession.stopListening()
                }
            }
        case .liveMic:
            break
        }
    }

    private func armLongPressTimer(deadline: TimeInterval, keyDownTimestamp: TimeInterval) {
        longPressTimer?.invalidate()
        let delay = max(0, deadline - keyDownTimestamp)
        longPressTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.handleLongPressDeadline()
        }
    }

    private func handleLongPressDeadline() {
        // `deadlineReached()` itself decides whether the key is still down
        // (it may have been released, and `keyUp` already resolved the
        // pending state, before this `Timer` fired).
        if longPressDetector.deadlineReached() {
            print("kibitz-voice-input: long-press Fn detected")
            voiceSession.startListening()
        }
    }

    private func handleSessionFinished() {
        // Live-mic's continuous restart loop (ticket #13): as soon as one
        // session's final transcript arrives and it tears down, start
        // listening again right away, for as long as live-mic stays
        // selected.
        if mode == .liveMic {
            voiceSession.startListening()
        }
    }

    private func teardownCurrentMode() {
        switch mode {
        case .doubleTapFn:
            doubleTapDetector = DoubleTapDetector(maxGap: doubleTapMaxGap)
        case .longPressFn:
            longPressTimer?.invalidate()
            longPressTimer = nil
            longPressDetector = LongPressDetector(threshold: longPressThreshold)
            voiceSession.stopListening()
        case .liveMic:
            voiceSession.stopListening()
        }
    }

    private func activateCurrentMode() {
        switch mode {
        case .doubleTapFn, .longPressFn:
            break // Fn-gated; nothing to do until a key event arrives.
        case .liveMic:
            // No gesture at all: start listening immediately, per ticket
            // #13's live-mic/VAD design.
            voiceSession.startListening()
        }
    }
}

let initialSettings = SettingsStore.load(from: settingsPath)
let micController = MicActivationController(voiceSession: voiceSession, initialMode: initialSettings.micActivationMode)

// MARK: - Permissions
//
// Per kibitz-v0-spec.md's "OS permission dependency" risk: fail closed
// (no capture, no hotkey interception, no mic recording) rather than
// degrading silently if a permission is missing.

guard AXIsProcessTrusted() else {
    print("""
    kibitz-voice-input: missing Accessibility permission, required for the \
    double-tap-Fn CGEventTap. Grant it in System Settings -> Privacy & \
    Security -> Accessibility, then relaunch.
    """)
    exit(1)
}

SFSpeechRecognizer.requestAuthorization { status in
    if status != .authorized {
        print("kibitz-voice-input: Speech Recognition permission not granted (status: \(status.rawValue)); double-tap Fn will fail to transcribe until it is.")
    }
}

switch AVCaptureDevice.authorizationStatus(for: .audio) {
case .authorized:
    break
case .notDetermined:
    AVCaptureDevice.requestAccess(for: .audio) { granted in
        if !granted {
            print("kibitz-voice-input: microphone permission denied; double-tap Fn will fail to record until it is granted.")
        }
    }
default:
    print("kibitz-voice-input: microphone permission not granted; grant it in System Settings -> Privacy & Security -> Microphone.")
}

// MARK: - Fn key detection via CGEventTap

/// Converts one `flagsChanged` `CGEvent` for the Fn key into a `KeyEvent`
/// and routes it to `MicActivationController`, which dispatches it to
/// whichever detector matches the currently-selected mic-activation mode
/// (ticket #13). Kept as a free function (not a closure capturing locals)
/// so it can be used directly as the event tap's C-compatible callback.
func handleFlagsChanged(event: CGEvent) {
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    guard keyCode == fnKeyCode else { return }

    let isFnDown = event.flags.contains(.maskSecondaryFn)
    let timestamp = TimeInterval(event.timestamp) / 1_000_000_000 // ns -> s
    let keyEvent = KeyEvent(isFnDown ? .down : .up, at: timestamp)

    micController.handleFnKeyEvent(keyEvent)
}

func eventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .flagsChanged {
        handleFlagsChanged(event: event)
    }
    return Unmanaged.passRetained(event)
}

let eventMask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)

guard let eventTap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .listenOnly,
    eventsOfInterest: eventMask,
    callback: eventTapCallback,
    userInfo: nil
) else {
    print("kibitz-voice-input: could not create the CGEventTap (check Accessibility permission)")
    exit(1)
}

let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
CGEvent.tapEnable(tap: eventTap, enable: true)

// MARK: - Settings polling (ticket #13)
//
// Re-reads the shared settings file on a short timer so a mic-activation-
// mode change made in `kibitz-menubar`'s settings panel (a separate
// process -- see this ticket's report on why these three Shell
// executables aren't unified) takes effect here without restarting this
// process. Scheduled on the same run loop `CFRunLoopRun()` drives below,
// in `.commonModes` so it keeps firing alongside the event tap's source.
let settingsPollTimer = Timer.scheduledTimer(withTimeInterval: settingsPollInterval, repeats: true) { _ in
    let latest = SettingsStore.load(from: settingsPath)
    micController.setMode(latest.micActivationMode)
}
RunLoop.current.add(settingsPollTimer, forMode: .common)

print("kibitz-voice-input: watching for Fn key activity (keycode \(fnKeyCode)); mic-activation mode: \(micController.mode)")
CFRunLoopRun()
