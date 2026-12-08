# kibitz v0: screen-watching voice mentor (shell + brain POC)

> Source of truth: https://github.com/pathara94/kibitz/issues/1 (tickets: #2-#11, #13)

## Problem Statement

As a software engineer, I spend long stretches heads-down in an editor, a browser-based coding exercise, or a Claude-powered interview-prep tool, without a peer around to sanity-check my thinking, nudge me toward a better approach, or quiz me the way a senior colleague would. I don't want to have to type to interact with this peer — that breaks flow — and I don't want a tool that watches everything on my screen; I want it strictly limited to the handful of apps and sites I actually use for this, with a clear way to see it's actually honoring that limit.

## Solution

`kibitz`: a two-process macOS app — a native **Shell** (Swift) and a portable **Brain** (Python) — that periodically glances at your screen *only* when an allowlisted app or site is focused, judges whether there's something worth a comment, and if so speaks exactly one acknowledgement, piece of advice, or question at a time, by voice. You reply by voice too (push-to-talk), with the transcript always visible. A status indicator on the floating icon shows, for the most recent glance attempt, whether it was allowed (and what was captured) or blocked by the allowlist.

## User Stories

1. As a user, I want kibitz to never capture my screen while a non-allowlisted app is focused, so that I can trust it with sensitive contexts (banking, messages, password managers) simply by never allowlisting them.
2. As a user, I want the capture gate enforced in the Shell itself, before any screenshot is taken, so that a bug or misconfiguration in the Brain can never cause an out-of-scope capture.
3. As a user, I want to allowlist whole native apps (e.g. VSCode) by identity, so that every window of that app is in scope without per-window configuration.
4. As a user, I want to allowlist specific sites within my browser (e.g. `leetcode.com`) rather than the whole browser, so that other tabs (email, unrelated browsing) are never captured just because the browser is focused.
5. As a user, I want to allowlist a specific path within a domain (e.g. one Claude Project's URL), so that only that interview-prep context is in scope, not every page on `claude.ai`.
6. As a user, I want the allowlist stored as a human-editable YAML file, so that I can add or remove entries myself without touching code.
7. As a user, I want kibitz to glance at my screen on a randomized interval rather than a fixed one, so that its attention doesn't feel mechanical or predictable.
8. As a user, I want most glances to end in silence, so that kibitz doesn't comment on every little thing and become a nag.
9. As a user, I want kibitz to sometimes give a brief acknowledgement with no question attached, so that it can feel encouraging without always demanding a response.
10. As a user, I want kibitz to sometimes offer unprompted advice or a solution, so that it can help even when I haven't asked.
11. As a user, I want kibitz to sometimes ask me exactly one Socratic question and then wait, so that it can teach/grill me the way a mentor would, without overwhelming me with several at once.
12. As a user, I want kibitz to enter a cooldown after speaking — not speaking again until I reply or a timeout passes — so that it doesn't pile on questions while I'm still thinking about the last one.
13. As a user, I want to trigger listening with a double-tap of the Fn key, so that I can reply by voice without touching the mouse or a visible UI element.
14. As a user, I want the option to switch the mic-activation mode to a long-press of the Fn key instead of double-tap, so that I can pick whichever gesture I find less error-prone.
15. As a user, I want the option to switch to a live/open-mic mode with voice-activity detection, so that I can skip explicit activation entirely if I decide I prefer that trade-off.
16. As a user, I want to see the live transcript of what's being sent to kibitz as I speak, so that I can catch speech-to-text errors before they confuse the conversation.
17. As a user, I want kibitz's responses read aloud via text-to-speech, so that I don't have to look away from my work to read them.
18. As a user, I want kibitz's spoken responses to also appear as text in a floating chat bubble, so that I can re-read something I heard but didn't fully catch.
19. As a user, I want a settings affordance reachable from the floating icon, so that I can tune glance interval, cooldown duration, and mic-activation mode myself without editing config files.
20. As a user, I want a status indicator on the floating icon reflecting the most recent glance attempt — allowed (and what app/site was captured) or blocked (not on the allowlist) — so that I can visually confirm kibitz is honoring the allowlist in real time.
21. As a user, I want kibitz's LLM backend to be provider-agnostic, so that I'm not locked into one vendor's pricing or availability.
22. As a user, I want kibitz to default to Gemini Flash's free tier for the POC, so that I can run it frequently without incurring cost while the behavior is still being tuned.
23. As a user, I want to be able to swap the provider to Anthropic or OpenAI later via a single config change, so that re-evaluating cost/quality once I have real usage data doesn't require rearchitecting anything.
24. As a developer, I want the Shell and Brain to communicate over a local Unix domain socket using newline-delimited JSON, so that the protocol is simple to inspect and debug by hand during development.
25. As a developer, I want the Brain's core orchestration logic (judge outcome selection, cooldown timing, pacing) built as a single module with the LLM provider, the Shell transport, and the clock/RNG all injected, so that the core behavior is fully testable without a real OS, network call, or wall-clock wait.
26. As a developer, I want OS-specific behavior (capture, focus/URL detection, hotkey interception, mic, TTS) isolated entirely inside the Shell, so that a future Windows or Linux port only requires a new Shell implementing the same IPC contract.
27. As a user, I do not want kibitz to remember anything across sessions in this version, so that the first thing we ship is the smallest possible loop to validate before adding persistence.

## Implementation Decisions

- **Process split (ADR 0001):** Shell (Swift, macOS) owns screen/window capture, focused-app and active-browser-URL detection, the floating icon + chat bubble + settings UI, mic input, hotkey interception, and TTS playback. Brain (Python, ADR 0002) owns the glance→judge→speak→cooldown orchestration and all LLM provider calls. They communicate over a Unix domain socket using newline-delimited JSON messages.
- **Capture gate lives in the Shell, not the Brain.** This is a clarification beyond ADR 0001's "Brain owns the allowlist logic": the actual allow/deny *decision gating the screenshot call* must execute in the Shell, since only the Shell can choose not to invoke the capture API. The Shell reads the same YAML allowlist file directly and evaluates the match (app bundle ID equality; for sites, domain equality plus optional path-prefix match) locally, independent of the Brain being reachable or correctly configured. The Brain receives only already-allowed glances and does not re-validate allowlist membership — it trusts its input.
- **Active browser URL detection via AppleScript (ADR 0003)**, not a browser extension — `osascript` queries against Chrome/Safari/Arc's scripting dictionary.
- **Allowlist format:** human-edited YAML (e.g. `~/.kibitz/allowlist.yaml`), entries shaped as `{type: app, bundle_id: ...}` or `{type: site, browser: ..., domain: ..., path_prefix: <optional>}`. v0 entries: VSCode (app), `leetcode.com` (site), `claude.ai` scoped to the path `/artifact/QEAhokRZbVRuVqmuLqJDeH` (site).
- **Judge outcome taxonomy:** every glance that passes the capture gate is judged by the vision LLM into exactly one of four outcomes — `silence` (expected majority), `acknowledgement`, `advice`, `question`. Only one outcome is ever surfaced per glance; a `question` outcome waits for a reply before another glance can result in speech.
- **Cadence defaults (tunable via settings):** glance interval randomized ~2–8 minutes while an allowlisted context is focused; cooldown after speaking lasts until either a reply is received or ~10 minutes of silence elapses.
- **Mic activation is a tri-state setting:** double-tap Fn (default, via a session-level `CGEventTap` watching `flagsChanged` on keycode 63, with user-side setup to disable macOS's own double-Fn dictation binding), long-press Fn, or live/open-mic with voice-activity detection. All three are implemented in v0, selectable from the settings UI.
- **Voice I/O:** STT and TTS both use native macOS frameworks (Speech framework, `AVSpeechSynthesizer`) by default, fully offline, no extra API key. The transcript of what STT captured is always shown in the chat bubble before/as it's sent. Designed to be swappable later (Wispr Flow for STT — confirmed to expose a developer API/WebSocket SDK; a cloud TTS voice for output) without changing the Brain.
- **Floating icon status indicator (new):** after every gate evaluation (whether or not the glance interval actually fired), the Shell updates the floating icon's visible state to reflect the latest decision — allowed (with the captured app/site identity) or blocked (not on the allowlist) — giving a continuously-visible, real-time confirmation that the gate is doing its job. This is a Shell-local concern; it does not require a Brain round-trip.
- **LLM provider abstraction:** a thin, hand-rolled interface (not a heavy multi-provider SDK) in the Brain, with Gemini Flash (free tier) as the v0 default purely for cost. Anthropic (Claude Haiku 4.5) and OpenAI (GPT-4o mini) remain one-config-line swaps, to be re-evaluated once real token-usage benchmarks exist from running the POC.
- **Memory (ADR-pending, not v0):** explicitly out of scope for this spec; see Further Notes.

## Testing Decisions

Test external behavior (inputs in, outputs out), never internal call sequencing — this is a greenfield repo, so there's no prior art to point to yet; these seams establish the convention going forward.

- **Brain seam:** the orchestration module (judge/cooldown/pacing), with the vision provider, the Shell transport, and the clock/RNG injected as fakes. Tests feed canned glances through a fake transport, assert the outgoing message against a fake provider's canned judge responses, and advance a controllable clock to assert cooldown/interval behavior deterministically — no real network call, no real wall-clock wait.
- **Shell seam:** the allowlist matching predicate (app bundle ID / domain / path-prefix matching) and the gate-decision function it feeds, unit-tested in isolation: given a focused-app/URL event, assert the allow/deny outcome and the resulting icon-status payload. Real `ScreenCaptureKit`, AppleScript calls, `CGEventTap`, and TTS/STT playback are treated as thin, untested OS glue around this seam.

## Out of Scope

- Persistent cross-session memory (deferred to the next slice; design already settled, see Further Notes).
- The Rust port of the Brain (planned once v0 behavior stabilizes, see ADR 0002).
- Windows/Linux Shells (architecture leaves room for them; neither is built now).
- gRPC/Protobuf for the Shell↔Brain IPC (revisit only alongside the Rust port).
- Wispr Flow STT integration and any cloud TTS voice (native macOS STT/TTS only for v0).
- Any allowlist entries beyond the three listed (Xcode explicitly excluded; the user doesn't use it).

## Further Notes

- **Memory, when built later:** modeled on Claude Code's own memory system — one small file per durable fact with frontmatter (`type: project | preference | correction | reference`), written opportunistically when something durable crystallizes in conversation (not on a timer), with a lightweight index for fast recall. Stored globally at `~/.kibitz/memory/` (not scoped per-app), since the useful memory is about the user, not about any one allowlisted context.
- Full design rationale lives in `docs/adr/0001-shell-brain-split.md`, `0002-brain-language-python-first.md`, and `0003-browser-url-via-applescript.md`; project vocabulary (Shell, Brain, Allowlist, Glance, Judge, Cooldown) is in `GLOSSARY.md`.
