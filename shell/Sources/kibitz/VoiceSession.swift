import AVFoundation
import Foundation
import KibitzAllowlist
import KibitzFocus
import KibitzGlance
import KibitzIPC
import KibitzVoice
import Speech

/// Owns one listen-and-transcribe session: starts the audio engine and
/// Speech recognizer on `startListening()`, prints the live transcript as
/// it updates, and on a final result sends the transcript to the Brain and
/// tears down the audio session so a later double-tap can start a fresh one.
///
/// Ticket #23 (live-mic self-echo): in live-mic mode specifically, a final
/// transcript that arrives while `Speaker` is speaking (or shortly after,
/// per `SpeechSuppressionGate`'s trailing grace) is discarded instead of
/// sent to the Brain as a `user_reply` -- see `finishListening`. Scoped to
/// live-mic mode only (`isLiveMicMode`) because double-tap/long-press are
/// user-gated: a deliberate key-press while/just-after kibitz speaks is
/// still genuine user intent and must not be discarded.
final class VoiceSession {
    private let connection: NDJSONConnection
    private let speakingActivity: SpeakingActivity
    private let allowlist: [AllowlistEntry]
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

    /// Whether live-mic mode is currently selected -- set by
    /// `MicActivationController` (which owns `mode`) right after it's
    /// constructed, mirroring how `onFinished` is wired. `nil` (never
    /// wired) is treated as "not live-mic", so suppression only ever
    /// activates once this is actually hooked up.
    var isLiveMicMode: (() -> Bool)?

    /// Called with each live, in-progress transcript as the Speech
    /// framework delivers partial results (ticket #24) -- set by
    /// `AppDelegate` to route into `ChatBubblePanel.showLiveTranscript`,
    /// same injection pattern as `onFinished`/`isLiveMicMode`. May fire on
    /// any thread (the recognition task's completion closure isn't
    /// documented to run on a particular one); the caller is responsible
    /// for hopping to the main actor before touching AppKit.
    var onLiveTranscriptUpdate: ((String) -> Void)?

    init(connection: NDJSONConnection, speakingActivity: SpeakingActivity, allowlist: [AllowlistEntry]) {
        self.connection = connection
        self.speakingActivity = speakingActivity
        self.allowlist = allowlist
    }

    /// Serializes every mutation of the state above. The CGEventTap callback
    /// (startListening) runs on the main run loop's thread, but
    /// SFSpeechRecognizer's completion closure (which calls finishListening)
    /// is not documented to run on any particular queue -- without this,
    /// a double-tap arriving just as a result is delivered races two
    /// threads over the same AVAudioEngine tap/isListening state. Also the
    /// reason `NDJSONConnection.send` (ticket #16) needs its own internal
    /// lock now: this queue calls `connection.send()` for a `user_reply`
    /// concurrently with `GlanceScheduler` calling it for a `glance` from
    /// the main actor, on the one connection they now share.
    private let queue = DispatchQueue(label: "kibitz.voice-session")

    func startListening() {
        queue.sync {
            guard !isListening else {
                print("kibitz: already listening, ignoring double-tap")
                return
            }
            guard let recognizer, recognizer.isAvailable else {
                print("kibitz: Speech recognizer unavailable (check Speech Recognition permission / locale support)")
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
                print("kibitz: could not start audio engine: \(error)")
                inputNode.removeTap(onBus: 0)
                return
            }

            isListening = true
            recognitionRequest = request
            print("kibitz: listening (mic active)")

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                guard let self else { return }
                if let result {
                    // Ticket #24: routed into the real chat bubble now,
                    // not just stdout -- ticket #10's original stdout
                    // print was an explicit, scoped-out stand-in for this.
                    let transcript = result.bestTranscription.formattedString
                    print("kibitz: transcript: \(transcript)")
                    self.onLiveTranscriptUpdate?(transcript)
                    if result.isFinal {
                        self.finishListening(finalTranscript: transcript, endedWithError: false)
                    }
                }
                if let error {
                    print("kibitz: recognition ended: \(error)")
                    self.finishListening(finalTranscript: nil, endedWithError: true)
                }
            }
        }
    }

    private func finishListening(finalTranscript: String?, endedWithError: Bool) {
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
            print("kibitz: stopped listening (mic inactive)")

            guard let finalTranscript, !finalTranscript.isEmpty else {
                // Ticket #19: a double-tap/long-press Fn session ending
                // cleanly with no speech at all is itself a deliberate
                // "check in on me" request -- live-mic is excluded since
                // its continuous listening naturally ends with nothing
                // said all the time; that's just ordinary silence, not a
                // deliberate press, so it stays a no-op (unchanged).
                //
                // Code-review finding: `endedWithError` must gate this too
                // -- a transient recognition failure (network hiccup,
                // audio glitch) also arrives here as a `nil` transcript,
                // and without this check it would be indistinguishable
                // from a deliberate press, silently capturing and sending
                // a screenshot on every such error instead of only on a
                // genuine "said nothing" ending.
                if isLiveMicMode?() != true, !endedWithError {
                    let connection = self.connection
                    let allowlist = self.allowlist
                    Task { @MainActor in
                        await Self.sendCheckInRequest(connection: connection, allowlist: allowlist)
                    }
                }
                return
            }

            let isLiveMic = isLiveMicMode?() == true

            // Ticket #23: only in live-mic mode -- double-tap/long-press
            // are user-gated, so a transcript arriving there is always
            // genuine user intent regardless of what `Speaker` is doing.
            if isLiveMic, speakingActivity.shouldSuppressTranscript() {
                print("kibitz: discarding live-mic transcript captured while kibitz was speaking: \"\(finalTranscript)\"")
                return
            }

            if isLiveMic {
                // Ticket #26: live-mic is explicitly out of scope for the
                // real-response feature below -- unchanged, plain
                // Cooldown-clearing `user_reply`.
                let message = UserReplyMessage.build(transcript: finalTranscript)
                do {
                    try connection.send(message)
                    print("kibitz: sent final transcript to Brain: \"\(finalTranscript)\"")
                } catch {
                    print("kibitz: failed to send transcript to Brain: \(error)")
                }
            } else {
                // Ticket #26: a deliberate trigger (double-tap/long-press
                // Fn) asks for a real response instead of just clearing
                // Cooldown. Capturing a screenshot is `async`, which this
                // `queue.sync` closure can't be -- fire it off as a
                // detached `Task` rather than blocking this lock on it.
                // `connection` is a reference type (safe to use from
                // another context) and `VoiceSession` isn't `@MainActor`,
                // but `WindowCapture`/`NSScreen` access is safest done on
                // the main actor, matching `GlanceScheduler`'s own capture
                // call.
                let connection = self.connection
                let allowlist = self.allowlist
                Task { @MainActor in
                    await Self.sendVoiceQuery(transcript: finalTranscript, connection: connection, allowlist: allowlist)
                }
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

    /// Captures a fresh screenshot of the frontmost window (not reused from
    /// the last ambient glance, which could be stale by the time a reply
    /// finishes) and sends it with `transcript` as one `voice_query`
    /// message (ticket #26). A `static` free function, not an instance
    /// method, so the detached `Task` in `finishListening` doesn't need to
    /// capture `self` -- it only needs `connection`/`allowlist`, both of
    /// which are themselves safe to use from any context (`connection`'s
    /// `send` has its own internal lock, ticket #16; `allowlist` is just
    /// data).
    ///
    /// Code-review finding: this must apply the exact same allowlist gate
    /// `GlanceScheduler.performGlance` applies before every other capture
    /// in this app -- without it, a deliberate voice reply asked while a
    /// non-allowlisted (possibly sensitive) app is frontmost would still
    /// screenshot and transmit it, silently bypassing the one hard privacy
    /// boundary this whole app is built around (`docs/design/ipc-protocol.md`:
    /// "the Shell never captures or sends on `.blocked`"). On a blocked
    /// context, falls back to a plain `user_reply` (Cooldown-clearing only,
    /// no screenshot, no response) rather than silently dropping the
    /// transcript entirely or sending it without a picture -- the allowlist
    /// is a hard gate, not a quality-of-service knob to route around.
    @MainActor
    private static func sendVoiceQuery(
        transcript: String, connection: NDJSONConnection, allowlist: [AllowlistEntry]
    ) async {
        guard let (focus, bundleID) = FocusDetection.currentFocusWithBundleID() else {
            print("kibitz: voice query: no frontmost app detected, dropping reply")
            return
        }
        let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
        guard CaptureGate.shouldCapture(for: decision) else {
            print("kibitz: voice query: blocked context, falling back to a plain reply (no screenshot sent)")
            do {
                try connection.send(UserReplyMessage.build(transcript: transcript))
            } catch {
                print("kibitz: failed to send fallback reply to Brain: \(error)")
            }
            return
        }
        do {
            let imageData = try await WindowCapture.captureFocusedWindowPNG(bundleID: bundleID)
            let message = VoiceQueryMessage.build(transcript: transcript, imageData: imageData)
            try connection.send(message)
            print("kibitz: sent voice query (\(imageData.count) bytes image) to Brain: \"\(transcript)\"")
        } catch {
            print("kibitz: voice query capture/send failed: \(error)")
        }
    }

    /// Ticket #19's on-demand trigger: a double-tap/long-press Fn session
    /// that ended with no speech at all still sends a `check_in_request`
    /// (fresh screenshot, no transcript -- there's none to send). Same
    /// allowlist/capture-gate check as `sendVoiceQuery`, since this is
    /// another real capture call site, but with no transcript to fall
    /// back to a plain reply with on a blocked context -- there's simply
    /// nothing to send there, silently.
    @MainActor
    private static func sendCheckInRequest(connection: NDJSONConnection, allowlist: [AllowlistEntry]) async {
        guard let (focus, bundleID) = FocusDetection.currentFocusWithBundleID() else {
            print("kibitz: check-in request: no frontmost app detected, dropping")
            return
        }
        let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
        guard CaptureGate.shouldCapture(for: decision) else {
            print("kibitz: check-in request: blocked context, dropping (no screenshot sent)")
            return
        }
        do {
            let imageData = try await WindowCapture.captureFocusedWindowPNG(bundleID: bundleID)
            let message = CheckInRequestMessage.build(imageData: imageData)
            try connection.send(message)
            print("kibitz: sent check-in request (\(imageData.count) bytes image) to Brain")
        } catch {
            print("kibitz: check-in request capture/send failed: \(error)")
        }
    }
}
