import Foundation
import KibitzSettings
import KibitzVoice

/// Owns which activation strategy -- double-tap Fn, long-press Fn, or
/// live-mic/VAD -- is currently wired to `voiceSession`, chosen from
/// `Settings.micActivationMode`, and switches between them at runtime when
/// `setMode` reports a change. Tearing down the old strategy before
/// installing the new one (cancelling a pending long-press `Timer`,
/// force-stopping an active live-mic session) is what makes a mode switch
/// take effect without restarting -- the acceptance criterion ticket #13
/// was built around. Ticket #16 wires `setMode` to `SharedSettings`'
/// subscription instead of this controller's own settings-file poll, so
/// it still takes effect immediately, just without the poll.
///
/// `DoubleTapDetector`/`LongPressDetector` are the tested, pure decision
/// seams in `KibitzVoice`; everything else here (the real `Timer`
/// scheduling) is OS glue.
final class MicActivationController {
    private let voiceSession: VoiceSession

    // Code-review finding (ticket #16): `mode` is written only from the
    // main thread (`setMode`, called from the Fn-key event tap and from
    // `SharedSettings`'s subscription, both main-thread), but
    // `handleSessionFinished` reads it from whatever thread
    // `SFSpeechRecognizer`'s completion handler happens to call
    // `VoiceSession.onFinished` on -- not guaranteed to be the main
    // thread. A lock-guarded backing property (mirroring `VoiceSession`'s
    // own `queue`-guarded state, just above) makes every read/write of
    // `mode` atomic without changing any call site's logic/ordering.
    private let modeLock = NSLock()
    private var uncheckedMode: MicActivationMode
    private(set) var mode: MicActivationMode {
        get { modeLock.lock(); defer { modeLock.unlock() }; return uncheckedMode }
        set { modeLock.lock(); uncheckedMode = newValue; modeLock.unlock() }
    }

    private var doubleTapDetector: DoubleTapDetector
    private var longPressDetector: LongPressDetector
    private var longPressTimer: Timer?

    /// Max gap between the first tap's key-up and the second tap's
    /// key-down that still counts as a double-tap. Not independently
    /// tuned; 0.3s is a common double-click-style default.
    private let doubleTapMaxGap: TimeInterval = 0.3

    /// How long Fn must be held down before it counts as a long-press
    /// rather than an incidental tap. Not independently tuned; long enough
    /// to be a deliberate hold, short enough not to feel unresponsive.
    private let longPressThreshold: TimeInterval = 0.6

    init(voiceSession: VoiceSession, initialMode: MicActivationMode) {
        self.voiceSession = voiceSession
        self.uncheckedMode = initialMode
        self.doubleTapDetector = DoubleTapDetector(maxGap: doubleTapMaxGap)
        self.longPressDetector = LongPressDetector(threshold: longPressThreshold)
        voiceSession.onFinished = { [weak self] in
            self?.handleSessionFinished()
        }
        activateCurrentMode()
    }

    /// Call whenever a new mic-activation mode is selected (ticket #16:
    /// driven by `SharedSettings.subscribe`, not this controller's own
    /// poll). A no-op if `newMode` matches the current mode.
    func setMode(_ newMode: MicActivationMode) {
        guard newMode != mode else { return }
        print("kibitz: mic-activation mode changed: \(mode) -> \(newMode)")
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
                print("kibitz: double-tap Fn detected")
                voiceSession.startListening()
            }
        case .longPressFn:
            switch event.kind {
            case .down:
                let deadline = longPressDetector.keyDown(at: event.timestamp)
                armLongPressTimer(deadline: deadline, keyDownTimestamp: event.timestamp)
            case .up:
                if longPressDetector.keyUp(at: event.timestamp) {
                    print("kibitz: long-press Fn released, stopping")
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
            print("kibitz: long-press Fn detected")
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
