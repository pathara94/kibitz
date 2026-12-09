# Push-to-talk voice input (double-tap Fn)

Established by ticket [#10](https://github.com/pathara94/kibitz/issues/10) (Push-to-talk voice input). See `kibitz-v0-spec.md`'s "Mic activation is a tri-state setting" and "Voice I/O" bullets under Implementation Decisions, and the "Dictation-binding conflict" entry in Risks & Mitigations, for the originating decisions.

This file covers the default mic-activation mode only — double-tap Fn. The other two tri-state modes (long-press Fn, live/open-mic VAD) are not built by this ticket.

## Required manual macOS setup

**This step cannot be performed by kibitz's code** — only a human with access to System Settings can do it, and macOS gives no API for an app to change it on the user's behalf.

Double-tap Fn only works as kibitz's push-to-talk trigger if macOS's own built-in double-Fn-tap dictation shortcut is disabled first. If it isn't, pressing Fn twice fires Apple's dictation UI (and possibly both that and kibitz's listener) instead of, or alongside, kibitz.

**Setup step (do this once, before using double-tap Fn with kibitz):**

1. Open **System Settings → Keyboard**.
2. Find **Press 🌐 Globe key to:** (on keyboards without a dedicated Globe/Fn key, this may read "Press Fn key to:").
3. Set it to **Do Nothing**.

If a later macOS update silently restores this binding (an accepted, undetected risk per `kibitz-v0-spec.md`'s "Dictation-binding conflict" entry — kibitz does not check for or warn about this), repeat this step. The long-press Fn and live/open-mic alternatives in settings are the fallback if double-tap Fn stops behaving as expected and this setup can't be immediately redone.

## Also required: OS permissions

Separately from the dictation-binding setup above, `kibitz-voice-input` needs three standard macOS permission grants the first time it runs. Per `kibitz-v0-spec.md`'s "OS permission dependency" risk, it fails closed (refuses to proceed) rather than degrading silently if any of these is missing:

- **Accessibility** (System Settings → Privacy & Security → Accessibility) — required for the `CGEventTap` that watches the Fn key. Without this, `CGEventTap` creation fails and the process exits.
- **Microphone** (System Settings → Privacy & Security → Microphone) — required for `AVAudioEngine` to capture audio.
- **Speech Recognition** (System Settings → Privacy & Security → Speech Recognition) — required for `SFSpeechRecognizer`.

## Mechanism

- A session-level `CGEventTap` watches `flagsChanged` events where the originating keycode (`CGEventField.keyboardEventKeycode`) is `63` (Fn), per `kibitz-v0-spec.md`.
- Each press/release transition is fed, as a `KeyEvent`, to the pure `DoubleTapDetector` (`shell/Sources/KibitzVoice/DoubleTapDetector.swift`) — a state machine deciding double-tap vs. single-tap vs. two-taps-too-far-apart from a configurable max gap between the first tap's key-up and the second tap's key-down. This is the one part of the mechanism that's unit-tested (see Testing, below); everything else here is OS/hardware glue.
- On a completed double-tap, `kibitz-voice-input` starts `AVAudioEngine` capture and an `SFSpeechRecognizer` recognition task (`requiresOnDeviceRecognition = true`, per `kibitz-v0-spec.md`'s Voice I/O decision), prints the live transcript to stdout as each partial result arrives, and on the final (non-partial) result, builds and sends a `user_reply` message (`shell/Sources/KibitzVoice/UserReplyMessage.swift`) to the Brain over the existing `KibitzIPC` socket — see `ipc-protocol.md`'s message table.

**Printing the live transcript to stdout is a deliberate stand-in for the chat bubble.** The ticket's acceptance criteria describe the transcript appearing "in the chat bubble," but no floating chat-bubble UI exists yet in this repo (per `kibitz-v0-spec.md`, it's part of the Shell's not-yet-built floating icon/bubble UI). Building that UI was not in scope for ticket #10 and is not built by this change; stdout output is the honest, checkable substitute until that UI lands.

## Testing

Per `kibitz-v0-spec.md`'s Testing Decisions and this project's established precedent (e.g. `kibitz-gate-check`'s real `NSWorkspace`/`osascript` glue): only the pure logic is unit-tested.

- **`DoubleTapDetector`** (`shell/Tests/KibitzVoiceTests/DoubleTapDetectorTests.swift`): the timing-window state machine, driven with synthetic timestamps — double-tap-within-gap, single-tap-never-completes, two-taps-too-far-apart, and the inclusive boundary at exactly `maxGap`.
- **`UserReplyMessage.build(transcript:)`** (`shell/Tests/KibitzVoiceTests/UserReplyMessageTests.swift`): the `user_reply` NDJSON-ready dict shape.
- **Not unit-tested, by design:** the real `CGEventTap` registration, `SFSpeechRecognizer`/`AVAudioEngine` capture and transcription, and permission requests — all OS/hardware glue that can't be exercised deterministically (or, in a sandboxed/headless environment, at all) in a test.

## Implementations

- **Pure logic (Swift):** `shell/Sources/KibitzVoice/` (`KeyEvent`, `DoubleTapDetector`, `UserReplyMessage`); tests in `shell/Tests/KibitzVoiceTests/`.
- **OS glue (thin, untested per `kibitz-v0-spec.md`'s Testing Decisions):** `shell/Sources/kibitz-voice-input/main.swift` — one-shot process entry point; connects to the Brain the same way `kibitz-shell` does, creates the `CGEventTap`, owns the `AVAudioEngine`/`SFSpeechRecognizer` session, and runs `CFRunLoopRun()`.

## What this ticket does not verify end-to-end

Built and confirmed to compile (`swift build`) and connect to a Brain-shaped Unix socket in a sandboxed development environment, but **not** exercised with a real keyboard, microphone, or granted OS permissions — that requires a human at a real Mac with Accessibility/Microphone/Speech-Recognition permissions granted. Specifically unverified by this ticket's own testing: that a real double-tap of the physical Fn key is detected by the real `CGEventTap`; that live transcription actually appears as speech is recognized; that the dictation-binding workaround above actually prevents macOS's own dictation UI from also firing. A human running `kibitz-voice-input` on their own Mac, after completing the setup step above, is required to confirm these.
