# Shell↔Brain IPC protocol

Established by ticket [#2](https://github.com/pathara94/kibitz/issues/2) (Shell↔Brain IPC skeleton). Future tickets that add new message types should follow this framing rather than inventing a new one.

## Transport

A local Unix domain socket. The Brain binds and listens; the Shell connects as a client.

- **Socket path:** `~/.kibitz/run/kibitz.sock` by default (overridable via `--socket` on the Brain, or a path argument on the Shell).
- **Socket permissions / trust boundary:** per `kibitz-v0-spec.md`'s Risks & Mitigations, this should be `0600` under the user's own runtime directory. Not yet enforced by this skeleton — the directory is created with default permissions; tightening this is follow-up work, not part of ticket #2's acceptance criteria.
- **Reconnection:** the Brain's accept loop re-accepts a new client after the previous one disconnects (`ConnectionClosed`), without needing to be restarted. The Shell retries connecting with a fixed short backoff if the Brain isn't reachable yet.

## Framing

Newline-delimited JSON (NDJSON): each message is exactly one JSON object, UTF-8 encoded, followed by a single `\n`. No length prefix, no batching multiple objects per line.

```
{"type": "ping"}\n
```

A reader (`NDJSONConnection` on both sides) buffers bytes until it sees a `\n`, then parses everything before it as one JSON object. Receiving 0 bytes from the socket (peer closed) raises/throws `ConnectionClosed` — callers should treat this as "reconnect," not a crash.

Every message is a JSON object with at least a `"type"` field naming the message.

## Messages defined so far

| `type` | Direction | Shape | Meaning |
| --- | --- | --- | --- |
| `ping` | Shell → Brain | `{"type": "ping"}` | Liveness/transport check. |
| `pong` | Brain → Shell | `{"type": "pong"}` | Reply to `ping`. |
| `glance` | Shell → Brain | `{"type": "glance", "identity": {"kind": "app", "bundle_id": "..."}` or `{"kind": "site", "browser": "...", "url": "..."}, "image_base64": "<base64-encoded PNG bytes>"}` | A real screenshot of the focused window, sent only after the Shell's capture gate (ticket #3) has already allowed the current `Focus` — the Shell never captures or sends on `.blocked`. `identity` mirrors the matched `Focus` case (`app`/`site`) so the Brain can log/judge against the same identity the gate matched on. NDJSON is one JSON object of text per line, so the raw image bytes can't travel unencoded; they're base64-encoded inline here rather than given a second, binary transport mode, at the cost of ~33% size overhead versus raw bytes — acceptable for v0's one local screenshot per Glance. As of ticket [#8](https://github.com/pathara94/kibitz/issues/8), the Brain decodes the image and hands it to a real, per-connection `JudgeLoop.on_glance()` (see `orchestrator.py`), which judges it via the real `GeminiFlashProvider` and, for a non-silence outcome, sends a `speak` message back (below) and enters Cooldown; a `silence` outcome produces no reply at all. No `glance_result` reply is sent back over *this* message (that pairing is `glance_request`/`glance_result`, not yet implemented — see below); `speak` is a separate, asynchronous reply, not a direct response to `glance`. |
| `speak` | Brain → Shell | `{"type": "speak", "outcome": "acknowledgement" \| "advice" \| "question", "text": "<string>"}` | Sent by `JudgeLoop.on_glance()` (ticket #4, wired to a real provider by ticket #8) for any non-silence judge outcome — never for `silence`, which produces no message at all. `outcome` is one of the three non-silence entries in GLOSSARY.md's four-outcome Judge taxonomy; `text` is the provider's actual spoken-text content (from `GeminiFlashProvider`'s `JudgeResult`, see `providers/gemini.py`), carried through so the Shell has real words to show, not just the bare outcome name. The Brain enters Cooldown immediately after sending this, so at most one `speak` arrives before a `user_reply` or the Cooldown timeout. Shell-side (ticket #8): `shell/Sources/KibitzChat/ChatBubble.swift`'s pure `ChatBubbleContent.decide`/`ChatBubbleState.apply` decide what to show and *replace* (never queue) the floating chat bubble's current message; the real `NSPanel` rendering lives in `shell/Sources/kibitz-glance-loop/main.swift`. |
| `user_reply` | Shell → Brain | `{"type": "user_reply", "transcript": "<final speech-to-text transcript>"}` | Sent by ticket [#10](https://github.com/pathara94/kibitz/issues/10)'s double-tap-Fn voice input once the Speech framework reports a final (non-partial) transcript. Per `kibitz-v0-spec.md`'s Cadence defaults, receiving this clears the Brain's Cooldown via `JudgeLoop.on_reply()` — wired as of ticket [#8](https://github.com/pathara94/kibitz/issues/8): `handle_one_message` now dispatches `user_reply` to the connection's `JudgeLoop.on_reply()`. (Ticket #8 itself is text-only/voiceless and doesn't exercise this path from the Shell — no new Shell code sends `user_reply` as part of that ticket — but the Brain-side dispatch gap `user_reply`'s original row here flagged is now closed.) Ticket [#11](https://github.com/pathara94/kibitz/issues/11) added the receipt log line (`handle_one_message` logs the transcript's length and whether Cooldown was actually cleared — deliberately never the transcript text itself, to avoid reintroducing the durable copy that on-device STT already avoids) and end-to-end tests proving a reply during Cooldown lets the next glance reach the provider again, and that a reply outside Cooldown is a harmless logged no-op. Built by the pure `KibitzVoice.UserReplyMessage.build(transcript:)` in `shell/Sources/KibitzVoice/UserReplyMessage.swift`. |

Later tickets will add the messages already anticipated in `kibitz-v0-spec.md` (`glance_request`/`glance_result`, `settings_update`, `provider_status`) — each should get its own row here, with its exact field shape, when the ticket that implements it lands. This file is the place that table grows, not the feature spec.

## Implementations

- **Brain (Python):** `brain/src/kibitz_brain/ipc.py` (`NDJSONConnection`, `BrainServer`, `ConnectionClosed`, `handle_one_message`, `summarize_glance`, `decode_glance_image`); process entry point `brain/src/kibitz_brain/main.py` (`serve_forever` constructs one `JudgeLoop` — real `GeminiFlashProvider`, the connection itself as transport, a real wall clock, `random.Random()` — per accepted Shell connection, per ticket #8). The orchestration core (`JudgeLoop`, `JudgeResult`) is `brain/src/kibitz_brain/orchestrator.py`; the real provider is `brain/src/kibitz_brain/providers/gemini.py`.
- **Shell (Swift):** `shell/Sources/KibitzIPC/` (`NDJSONConnection`, `Client`, `ConnectionClosed`); process entry point `shell/Sources/kibitz-shell/main.swift`. The `glance` message is built by `shell/Sources/KibitzGlance/` (`CaptureGate`, `GlanceMessage`, and — since ticket #8 — the shared `WindowCapture.captureFocusedWindowPNG` ScreenCaptureKit call) and sent by the one-shot `shell/Sources/kibitz-glance-check/main.swift` and the persistent `shell/Sources/kibitz-glance-loop/main.swift` (ticket #8's end-to-end glance→judge→speak loop, text only), both of which also use the shared `KibitzFocus.FocusDetection` for focus detection. The `user_reply` message is built by `shell/Sources/KibitzVoice/UserReplyMessage.swift` and sent from `shell/Sources/kibitz-voice-input/main.swift`. The `speak` message is received and turned into chat-bubble display state by `shell/Sources/KibitzChat/ChatBubble.swift`, rendered by `kibitz-glance-loop`'s `ChatBubblePanel`.
