# Stage 5: Initial Zoom Out Review

**Target:** `docs/design/kibitz-v0-spec.md` (full document, Feature-Spec-Only — no Detailed Implementation Plan section exists)
**Goldfish Context:** `GLOSSARY.md`, `docs/adr/0001-shell-brain-split.md`, `docs/adr/0002-brain-language-python-first.md`, `docs/adr/0003-browser-url-via-applescript.md`
**Reviewers:** Skeptical Architect (Zoom Out Goldfish), Inventive Catalyst Goldfish

---

## Skeptical Architect (Zoom Out Goldfish)

Context Sufficiency (Standard §0): Passes. Problem Statement + Solution + User Stories give a clear, sufficient high-level objective and motivation; no blocking context gap. The repo was confirmed docs-only (no source tree yet), so the "Leverage Existing" vector applies only at the library/framework level, which the spec already handles reasonably (native macOS Speech/AVSpeechSynthesizer instead of bespoke STT/TTS; a thin hand-rolled LLM provider interface explicitly rejecting a heavy multi-provider SDK).

1. **Severity:** Major
   **Affected Scope:** "Implementation Decisions" — "Capture gate lives in the Shell, not the Brain"
   **Simplicity Rationale:** This bullet openly states it is "a clarification beyond ADR 0001's 'Brain owns the allowlist logic'" and goes further — the Brain "does not re-validate allowlist membership — it trusts its input," implying the Brain no longer meaningfully owns allowlist logic at all. ADR 0001 is explicit that the Brain owns "the allowlist, the speak/stay-silent decision..." The spec silently redefines that ownership split rather than amending/superseding the ADR. This may be the right technical call (gating at the actual capture call site is arguably the correct root-cause fix), but the ADR needs to be updated/superseded, not quietly overridden in a feature spec.

2. **Severity:** Major
   **Affected Scope:** "Implementation Decisions" — "Mic activation is a tri-state setting"
   **Simplicity Rationale:** YAGNI violation. The spec commits to building and shipping *three* full input-activation mechanisms in v0 — double-tap Fn, long-press Fn, and live/open-mic VAD — all selectable from settings, with no stated signal that all three are needed to validate the core loop. This contradicts the document's own stated philosophy in User Story 27 ("the first thing we ship is the smallest possible loop to validate before adding persistence"). One default is sufficient to validate whether ambient voice mentoring works; the other two are speculative configuration surface for a problem ("which gesture is less error-prone") that hasn't yet been shown to matter.

3. **Severity:** Nit
   **Affected Scope:** Same bullet ("via a session-level `CGEventTap` watching `flagsChanged` on keycode 63, with user-side setup to disable macOS's own double-Fn dictation binding")
   **Simplicity Rationale:** Altitude drop. This is a feature-spec document, yet this line drops to concrete API/event names and a specific numeric keycode plus an OS-setting workaround. The decision worth recording at this altitude is "double-tap Fn via a system-level key-event hook"; the specific class/event name/keycode belong in an implementation plan.

4. **Severity:** Nit
   **Affected Scope:** "Further Notes" — memory design paragraph
   **Simplicity Rationale:** Memory is correctly scoped out of v0. But the paragraph still speculatively designs the deferred feature's file format (frontmatter schema, file-per-fact convention, index). A one-line pointer ("design TBD, modeled loosely on Claude Code's memory system") would keep this at the appropriate altitude without pre-committing to a schema before it's needed.

5. **Severity:** Nit
   **Affected Scope:** "Implementation Decisions" — allowlist format bullet (the `claude.ai` path `/artifact/QEAhokRZbVRuVqmuLqJDeH`)
   **Simplicity Rationale:** A hardcoded, opaque artifact ID is embedded directly in the architecture document. That's configuration data (belongs in `~/.kibitz/allowlist.yaml`), not an architectural decision; stating the entry type generically ("the user's interview-prep Claude Project page") would keep the spec focused on the shape of the decision.

No Blocker-level findings. The document is otherwise well-scoped: it correctly defers memory, the Rust port, Windows/Linux shells, gRPC, and extra allowlist entries to Out of Scope, avoids a heavy provider SDK, and keeps OS-specific concerns in the Shell consistent with ADR 0001/0002/0003.

---

## Inventive Catalyst Goldfish

Strengths already correctly resolved, not flagged below: the Shell/Brain process split with injected provider/transport/clock-RNG (dependency inversion for testability), the tri-state mic-activation design (segmentation instead of forcing one gesture), and the swappable LLM provider abstraction (intermediary/strategy pattern avoiding vendor lock-in).

1. **Severity:** Major
   **Affected Scope:** "Implementation Decisions — Capture gate lives in the Shell, not the Brain"
   **False Compromise:** The spec treats Shell-only gating as sufficient to guarantee the "hard privacy gate, full stop" invariant (per GLOSSARY's Allowlist entry), yet explicitly instructs the Brain to "trust its input" and never re-validate allowlist membership. The entire privacy boundary — protecting the banking/messaging/password-manager contexts User Story 1 names as the reason this feature must be trustworthy — rests on a single implementation (the Shell's local YAML-matching code) with no independent corroborating check anywhere downstream. A bug in that one matching function has no second line of defense.
   **Proposed Resolution:** Beforehand Cushioning — give the Brain a cheap, independent tripwire: it receives the matched allowlist-entry identity alongside each glance and fails safe (drops the glance, logs loudly) if that identity is inconsistent with its own read of the allowlist file. Alternatively, Self-Service: a periodic reconciliation/audit loop diffing what was actually captured against the allowlist file.
   **Secondary Liabilities:** Either option reintroduces some of the duplicate-allowlist-knowledge complexity the current design deliberately avoided, and erodes the stated benefit that gating works "independent of the Brain being reachable or correctly configured." A reconciliation loop adds an async auditing component with its own failure modes.

2. **Severity:** Major
   **Affected Scope:** "Judge outcome taxonomy" and "Testing Decisions — Brain seam"
   **False Compromise:** The spec defines exactly four judge outcomes as if the vision-LLM call always succeeds, and the testing section only exercises canned judge responses. A fifth, unstated case — the provider call errors, times out, or gets rate-limited — is never named, even though the v0 default is Gemini Flash's *free tier*, chosen "purely for cost," making rate-limit/timeout failures a near-certainty under sustained 2–8 minute glancing.
   **Proposed Resolution:** Beforehand Cushioning — add a fifth, explicit judge outcome (`error`/`unavailable`) with a deterministic fallback (treat as silence, back off the next interval, surface a distinct status-indicator state), exercised through the already-injected provider fake in the Brain seam tests.
   **Secondary Liabilities:** Small amount of added branching/backoff logic and one more icon/status state the Shell must render — modest scope growth proportionate to the risk the free-tier choice already created.

3. **Severity:** Nit
   **Affected Scope:** "Implementation Decisions — Floating icon status indicator (new)"
   **False Compromise:** "Continuously-visible, real-time confirmation" updated on "every gate evaluation" assumes gate evaluation is cheap at high frequency without specifying what triggers it (event vs. poll timer). Active-browser-URL detection via synchronous AppleScript/`osascript` (ADR 0003) carries real per-call latency/process-spawn cost. If gate evaluation is polled rather than reacting to focus-change notifications, this silently reintroduces the overhead the randomized 2–8 minute glance cadence was designed to avoid.
   **Proposed Resolution:** Inversion — drive gate evaluation off macOS focus/tab-change notifications (`NSWorkspace` app-activation events) so the AppleScript query fires only on an actual transition.
   **Secondary Liabilities:** Event-driven focus tracking adds OS-notification plumbing and needs debouncing near rapid app-switch boundaries, versus a simpler but costlier poll loop.

4. **Severity:** Nit
   **Affected Scope:** "Capture gate lives in the Shell" vs. GLOSSARY.md's Allowlist/Brain entries and ADR 0001
   **False Compromise:** The spec quietly reassigns sole ownership of allowlist matching from Brain to Shell, calling it a "clarification," but neither GLOSSARY.md nor ADR 0001 — the documents this spec cites as the project's vocabulary and design-rationale source of truth — is updated to match. Two canonical documents now disagree about where allowlist ownership lives.
   **Proposed Resolution:** Segmentation — separate "allowlist file format/schema" from "allowlist enforcement/matching" as distinct vocabulary concerns, and update GLOSSARY.md/ADR 0001 to state plainly that matching/enforcement is Shell-owned while the Brain is allowlist-agnostic.
   **Secondary Liabilities:** None architecturally — a documentation-consistency fix — but requires ongoing discipline to keep ADRs/GLOSSARY synced whenever a later spec overrides them.

---

## Cross-Reviewer Agreement

Both reviewers, independently and with no shared context, converged on the same Major finding from different angles: the zoom-out reviewer flagged the ADR/spec ownership contradiction as a documentation-consistency problem; the inventive-catalyst reviewer flagged the same gap as a single-point-of-failure security problem (no corroborating check on the privacy-critical gate). That convergence is itself a signal this is the most load-bearing finding in this stage.
