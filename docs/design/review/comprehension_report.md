# Stage 6: Comprehension Test

**Target:** `docs/design/kibitz-v0-spec.md` (entire file, FeatureRange only — no Detailed Implementation Plan section exists)
**Goldfish Context:** none (comprehension tests self-containment; the document was read strictly on its own terms)
**Reviewer:** Comprehension Goldfish (naive reader, zero institutional knowledge)

---

## What this proposes

The document is a v0 feature spec for `kibitz`, a two-process macOS application: a native Swift "Shell" and a portable Python "Brain." It periodically takes screenshots ("glances") of the user's screen, but only while a user-maintained YAML allowlist shows the focused app or browser site/path is in scope. A vision LLM "judges" each allowed glance into one of four outcomes — silence (the common case), acknowledgement, advice, or question — and speaks at most one of these via TTS, then enters a cooldown. The user can reply by voice (double-tap Fn, long-press Fn, or an open-mic/VAD mode), sees a live transcript and a floating chat bubble, and can adjust interval/cooldown/mic-mode from a settings UI reachable off a floating icon that also shows real-time allow/deny status. The LLM backend is provider-swappable (Gemini Flash free tier by default for v0). The spec enumerates 27 user stories, implementation decisions, a testing strategy (external-behavior seams for Brain orchestration and Shell gate-matching), and an explicit out-of-scope list (persistent memory, Rust Brain port, Windows/Linux shells, gRPC, Wispr Flow STT, cloud TTS, any allowlist entries beyond three named ones).

## How the existing system works, per this document

There is no existing kibitz system — the document itself states this is a greenfield repo with "no prior art," so everything described is the target design for v0, not a system that currently runs. As described, the architecture-to-be has the Shell and Brain talking over a local Unix domain socket in newline-delimited JSON; critically, the allow/deny decision that gates whether a screenshot is even taken is enforced inside the Shell itself (reading the allowlist YAML directly), not inside the Brain, so the Brain only ever receives glances that were already permitted and never re-checks them. Browser URL/domain detection is done via AppleScript (`osascript`) against each browser's scripting dictionary rather than a browser extension. Persistence/memory across sessions is explicitly not part of this version; a future design is sketched only as a non-binding note.

---

## Findings

1. **Severity:** Major
   **Affected Scope:** "Judge outcome taxonomy" bullet vs. "Cadence defaults" bullet vs. User Story 12
   **Discrepancy Description & Rationale:** The document gives two different accounts of what ends a cooldown. The judge-taxonomy bullet says only a `question` outcome "waits for a reply before another glance can result in speech." The cadence bullet says cooldown "after speaking" (not qualified to `question` outcomes) lasts until either a reply is received or ~10 minutes of silence elapses, and Story 12 frames cooldown as triggered by any "speaking." A naive reader cannot determine: (a) whether `acknowledgement`/`advice` outcomes also impose a reply-gated cooldown, and if so what counts as a qualifying "reply" when nothing was asked; or (b) whether, during cooldown, glances still fire on the normal interval and get silently discarded, or are skipped/suppressed entirely (relevant to the stated Gemini free-tier cost motivation in Story 22). This is a real mechanism gap, not just missing prose — it affects both UX (will kibitz respond to idle chatter as a "reply" to an acknowledgement?) and implementation (does cooldown gate the LLM call or just the speech output?).

2. **Severity:** Major
   **Affected Scope:** "Mic activation is a tri-state setting" bullet
   **Discrepancy Description & Rationale:** The default double-tap-Fn activation requires "user-side setup to disable macOS's own double-Fn dictation binding." This is stated as a hard prerequisite for the default behavior to work at all, but the document never explains what that setup involves (a System Settings toggle? a shortcut rebind?) nor links to where such instructions live. A reader implementing or using v0 per this spec cannot complete the default mic-activation flow from the document alone.

3. **Severity:** Major
   **Affected Scope:** "Floating icon status indicator (new)" bullet
   **Discrepancy Description & Rationale:** This bullet says the icon updates "after every gate evaluation (whether or not the glance interval actually fired)," implying gate evaluations happen on a cadence or trigger independent of (and apparently more frequent than) the randomized glance interval described earlier. The document never states what actually triggers a "gate evaluation" when it's decoupled from the glance timer — a focus-change event? continuous polling? some other cadence? Without this, the reader cannot tell how "real-time" the status indicator actually is, which is the entire stated point of the feature (Story 20's trust/verification goal).

4. **Severity:** Major
   **Affected Scope:** "Out of Scope"
   **Discrepancy Description & Rationale:** "Any allowlist entries beyond the three listed (Xcode explicitly excluded; the user doesn't use it)" is the only place Xcode is mentioned anywhere in the document. Calling out a specific exclusion implies Xcode was a candidate under earlier discussion, but nothing in the Problem Statement, User Stories, or Implementation Decisions ever raises Xcode as a possibility. This reads as a residue of an out-of-band conversation not reproduced in the spec — a self-containment failure: a fresh reader has no way to know why Xcode, specifically, needed calling out versus any other IDE.

5. **Severity:** Nit
   **Affected Scope:** "Voice I/O" bullet and "Out of Scope" — "Wispr Flow"
   **Discrepancy Description & Rationale:** "Wispr Flow" is named as a specific third-party STT product ("confirmed to expose a developer API/WebSocket SDK") with no definition or link. A reader unfamiliar with this product has only the surrounding context ("swappable later... for STT") to infer what it is. Low severity since it's explicitly out of scope for v0, but it is a project-specific/vendor-specific reference left unlinked.

6. **Severity:** Nit
   **Affected Scope:** "Further Notes" vs. first use of "Shell"/"Brain"/"Allowlist"/"Glance"/"Judge"/"Cooldown"
   **Discrepancy Description & Rationale:** The pointer to `GLOSSARY.md` for this project's core vocabulary appears only in the document's very last line, after all six terms have already been used extensively (starting in the Problem Statement and User Stories). Most terms end up operationally self-defined by the time of the Implementation Decisions section, so this is not a blocking gap — but a naive reader hits several pages of unexplained capitalized terms before either an inline definition or the glossary pointer arrives. Moving the glossary reference near first use (or adding a short terminology note up top) would remove the friction.

7. **Severity:** Nit
   **Affected Scope:** "Capture gate lives in the Shell, not the Brain" bullet — "the Shell reads the same YAML allowlist file directly"
   **Discrepancy Description & Rationale:** "the same... file" is resolvable only by inferring it refers back to the file implied by ADR 0001's original "Brain owns the allowlist logic" design mentioned in the preceding sentence — there's no explicitly introduced shared allowlist file for "same" to refer to on a first read. Minor wording tightening would remove the need for that inference.

8. **Severity:** Nit
   **Affected Scope:** Solution paragraph — "a portable Brain (Python)"
   **Discrepancy Description & Rationale:** "Portable" is used as a descriptor for Brain in the very first paragraph, but the rationale for that label (OS-specific behavior is isolated in the Shell so a future Windows/Linux Shell could reuse the same Brain) only appears at User Story 26, many sections later. Not a blocker since it's resolved within the document, but a naive reader is left wondering "portable in what sense?" for a while.

---

No finding above rises to Blocker level — the document is paraphrasable end-to-end and internally coherent on the whole; the issues are concentrated in a few specific mechanism interactions (cooldown/reply semantics, gate-evaluation cadence) and a couple of unlinked/under-contextualized references (the dictation-binding setup step, the Xcode callout, Wispr Flow).
