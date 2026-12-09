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
| `glance` | Shell → Brain | `{"type": "glance", "identity": {"kind": "app", "bundle_id": "..."}` or `{"kind": "site", "browser": "...", "url": "..."}, "image_base64": "<base64-encoded PNG bytes>"}` | A real screenshot of the focused window, sent only after the Shell's capture gate (ticket #3) has already allowed the current `Focus` — the Shell never captures or sends on `.blocked`. `identity` mirrors the matched `Focus` case (`app`/`site`) so the Brain can log/judge against the same identity the gate matched on. NDJSON is one JSON object of text per line, so the raw image bytes can't travel unencoded; they're base64-encoded inline here rather than given a second, binary transport mode, at the cost of ~33% size overhead versus raw bytes — acceptable for v0's one local screenshot per Glance. The Brain (ticket #5) only logs identity + decoded image size for now; no `glance_result` reply is sent back over this message (that pairing is `glance_request`/`glance_result`, not yet implemented — see below). |
| `user_reply` | Shell → Brain | `{"type": "user_reply", "transcript": "<final speech-to-text transcript>"}` | Sent by ticket [#10](https://github.com/pathara94/kibitz/issues/10)'s double-tap-Fn voice input once the Speech framework reports a final (non-partial) transcript. Per `kibitz-v0-spec.md`'s Cadence defaults, receiving this is *intended* to clear the Brain's Cooldown via `JudgeLoop.on_reply()` — **not yet wired as of ticket #10**: the Brain's `handle_one_message` doesn't yet dispatch `user_reply` to `JudgeLoop.on_reply()`, so sending this message currently has no effect on Cooldown until a later ticket connects it. Built by the pure `KibitzVoice.UserReplyMessage.build(transcript:)` in `shell/Sources/KibitzVoice/UserReplyMessage.swift`. |

Later tickets will add the messages already anticipated in `kibitz-v0-spec.md` (`glance_request`/`glance_result`, `speak`, `settings_update`, `provider_status`) — each should get its own row here, with its exact field shape, when the ticket that implements it lands. This file is the place that table grows, not the feature spec.

## Implementations

- **Brain (Python):** `brain/src/kibitz_brain/ipc.py` (`NDJSONConnection`, `BrainServer`, `ConnectionClosed`, `handle_one_message`, `summarize_glance`); process entry point `brain/src/kibitz_brain/main.py`.
- **Shell (Swift):** `shell/Sources/KibitzIPC/` (`NDJSONConnection`, `Client`, `ConnectionClosed`); process entry point `shell/Sources/kibitz-shell/main.swift`. The `glance` message is built by `shell/Sources/KibitzGlance/` (`CaptureGate`, `GlanceMessage`) and sent by the one-shot `shell/Sources/kibitz-glance-check/main.swift`, which also owns the real `ScreenCaptureKit` capture call. The `user_reply` message is built by `shell/Sources/KibitzVoice/UserReplyMessage.swift` and sent from `shell/Sources/kibitz-voice-input/main.swift`.
