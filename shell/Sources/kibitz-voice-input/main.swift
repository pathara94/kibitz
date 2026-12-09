import ApplicationServices
import AVFoundation
import Foundation
import KibitzIPC
import KibitzVoice
import Speech

/// OS glue for ticket #10 (push-to-talk voice input, double-tap Fn):
///
/// A `CGEventTap` watches `flagsChanged` events for keycode 63 (Fn) and
/// feeds them to `DoubleTapDetector` (the pure, unit-tested seam in
/// `KibitzVoice`). On a completed double-tap, it starts recording via
/// `AVAudioEngine` and transcribing via `SFSpeechRecognizer`, prints the
/// live transcript to stdout, and on the final transcript sends it to the
/// Brain as a `user_reply` message over the existing `KibitzIPC` socket.
///
/// Printing to stdout is a deliberate stand-in for "the chat bubble" named
/// in the ticket's acceptance criteria — building the actual floating
/// chat-bubble UI is out of scope here; see
/// docs/design/kibitz-v0-spec.md's "floating chat bubble UI" concept and
/// this ticket's own report for why that UI itself isn't built by this
/// change.
///
/// This file is OS/hardware glue (real `CGEventTap`, real microphone, real
/// Speech framework) and is intentionally not unit-tested, consistent with
/// kibitz-v0-spec.md's Shell seam ("Real `ScreenCaptureKit`, AppleScript
/// calls, `CGEventTap`, and TTS/STT playback are treated as thin, untested
/// OS glue") and this project's established precedent
/// (`kibitz-gate-check/main.swift`).

// MARK: - Configuration

let socketPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : Client.defaultSocketPath

/// Fn's virtual keycode, per kibitz-v0-spec.md's Mic activation decision.
let fnKeyCode: Int64 = 63

/// Max gap between the first tap's key-up and the second tap's key-down
/// that still counts as a double-tap. Not independently tuned for this
/// ticket; 0.3s is a common double-click-style default.
let doubleTapMaxGap: TimeInterval = 0.3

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
        queue.sync {
            guard isListening else { return }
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
    }
}

let voiceSession = VoiceSession(connection: connection)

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

// MARK: - Double-tap Fn detection via CGEventTap

var doubleTapDetector = DoubleTapDetector(maxGap: doubleTapMaxGap)

/// Converts one `flagsChanged` `CGEvent` for the Fn key into a `KeyEvent`
/// and feeds it to the pure `DoubleTapDetector`; on a completed double-tap,
/// starts a voice session. Kept as a free function (not a closure capturing
/// locals) so it can be used directly as the event tap's C-compatible
/// callback.
func handleFlagsChanged(event: CGEvent) {
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    guard keyCode == fnKeyCode else { return }

    let isFnDown = event.flags.contains(.maskSecondaryFn)
    let timestamp = TimeInterval(event.timestamp) / 1_000_000_000 // ns -> s
    let keyEvent = KeyEvent(isFnDown ? .down : .up, at: timestamp)

    if doubleTapDetector.handle(keyEvent) {
        print("kibitz-voice-input: double-tap Fn detected")
        voiceSession.startListening()
    }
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

print("kibitz-voice-input: watching for double-tap Fn (keycode \(fnKeyCode), max gap \(doubleTapMaxGap)s)")
CFRunLoopRun()
