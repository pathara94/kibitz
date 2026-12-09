# Goldfish Annotated Review Report

**Status: resolved** — 19/21 findings accepted and applied (auto accept); 2 declined (Issues 11, 12, both reviewer-flagged "no action required"). (Round 1: resolved, 18/18. Round 2: resolved, 22/23, 1 declined. Round 3: resolved, 18/19, 1 declined. Round 4: resolved, 16/17, 1 declined.)

**Target:** `docs/design/kibitz-v0-spec.md` (`full file`, lines 1-108)
**Round:** 5 of 5 (cap)
**Reviewers:** egm-design (Design Critic, `feature-spec-standard`), egm-structural (Structural, `feature-spec-standard`), egm-style (no standard mapped)

> No Blockers this round. All three Round 4 fixes (glance_request/glance_result handshake, Floating-icon/Judge vocabulary, open-mic/VAD privacy disclosure) were verified present, but two reviewers found each left residue elsewhere in the document — the same class of defect recurring just outside the patched spot.

## Prioritized Findings & AI Suggestions

### Issue 1 [`egm-design` / `egm-style`] — Severity: Major (convergent)
*   **Affected Scope:** Goals (line 16) vs. Risks & Mitigations open-mic bullet (line 102) vs. Mic activation bullet (line 71) (`design-5-1`, `style-5-1`)
*   **Discrepancy Description:** Goals promises a "hard, Shell-side privacy gate so only explicitly allowlisted apps/sites are ever captured." Open-mic/VAD mode is fully shipped in v0, and its scoping to allowlisted focus is disclosed as "not yet specified" — an open risk, not a commitment. This sits in tension with the Goal's unqualified "hard... ever" language.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Justification:*** Narrowing the Goal's wording to what's actually guaranteed (screen/visual capture) resolves the contradiction without having to commit to a behavior change this late in the spec.
*   ***Proposed Edit:*** Qualify the Goals bullet to scope the "hard... gate" promise explicitly to screen/visual capture.

### Issue 2 [`egm-design`] — Severity: Major
*   **Affected Scope:** Solution & Proposed Architecture (line 31) vs. Mic activation bullet (line 71) (`design-5-2`)
*   **Discrepancy Description:** The Solution overview says replies are "push-to-talk by default," but the actual default (double-tap Fn) is a toggle gesture, not hold-to-talk. "Push-to-talk" isn't a GLOSSARY.md term and appears nowhere else.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Replace "push-to-talk by default" with "double-tap Fn by default" in the Solution overview.

### Issue 3 [`egm-design`] — Severity: Major
*   **Affected Scope:** Mic activation bullet (line 71) (`design-5-3`)
*   **Discrepancy Description:** Double-tap Fn's start condition is specified but its stop condition (how listening ends) is not — unlike long-press (release) and live/open-mic (VAD), which are self-terminating.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Add that double-tap Fn listening ends on a VAD-detected pause in speech (consistent with the mechanism already used for live/open-mic), or a fixed max duration as a fallback.

### Issue 4 [`egm-design`] — Severity: Major
*   **Affected Scope:** Judge outcome taxonomy vs. Cadence defaults (line 70) (`design-5-4`)
*   **Discrepancy Description:** `silence` is a defined Judge-outcome name; Cadence defaults reuses the bare word for an unrelated concept ("~10 minutes of silence elapses," meaning no reply). The document already avoids this exact collision elsewhere ("normal quiet operation" in Provider quota risk) but not here.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Change "~10 minutes of silence elapses" to "~10 minutes without a reply elapses."

### Issue 5 [`egm-design`] — Severity: Major
*   **Affected Scope:** Capture gate, Cadence defaults, Floating icon bullets (`design-5-5`)
*   **Discrepancy Description:** `glance_request`/`glance_result`, `settings_update`, and `provider_status` are all named, but the two highest-traffic messages — the Brain's spoken-output command and the Shell's reply-transcript message — are never named or shaped.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Name a `speak` message (Brain→Shell: outcome type + text) and a `user_reply` message (Shell→Brain: transcript text), alongside the Cadence defaults bullet.

### Issue 6 [`egm-design`] — Severity: Major
*   **Affected Scope:** OS permission dependency risk (line 95) (`design-5-6`)
*   **Discrepancy Description:** The fail-closed mitigation covers only Screen Recording and Accessibility permissions, omitting Microphone/Speech-Recognition permissions, which voice I/O (a stated Goal) depends on and which can be revoked independently.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Extend the OS permission dependency bullet to cover Microphone/Speech-Recognition permissions with the same fail-closed behavior (no recording without permission).

### Issue 7 [`egm-design`] — Severity: Major
*   **Affected Scope:** Risks & Mitigations (`design-5-7`)
*   **Discrepancy Description:** No risk entry covers the Brain process crashing or not running — no supervision/restart, and no icon state distinguishing "Brain is dead" from "quiet because nothing is noteworthy," despite Story 20's promise that the icon lets the user visually confirm kibitz is working.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Add a Brain-liveness risk entry: no process supervision/restart for v0; a dead Brain looks identical to healthy idle on the icon, accepted as a known gap.

### Issue 8 [`egm-style`] — Severity: Major
*   **Affected Scope:** Floating icon bullet (line 73) vs. Capture gate bullet (line 66) (`style-5-8`)
*   **Discrepancy Description:** "The randomized glance timer periodically runs its own gate check" reads as the Brain-owned timer performing the gate check itself, contradicting the emphatic Shell-only gating established in the Capture gate bullet.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Reword to attribute the check to the Shell, triggered by the timer's `glance_request`, not to the timer performing the check.

### Issue 9 [`egm-style`] — Severity: Major
*   **Affected Scope:** Floating icon bullet (line 73) (`style-5-9`)
*   **Discrepancy Description:** "Gate check" names both the UI-only focus-change check and the glance-timer-triggered capture-gating check, distinguished only by surrounding prose, not distinct terms — the same class of collision the Round 4 fix was meant to retire.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Rename to "icon-refresh check" (UI-only) and "capture gate check" (timer-triggered).

### Issue 10 [`egm-style`] — Severity: Major
*   **Affected Scope:** Mic activation bullet (line 71) / User Story 15 (`style-5-10`)
*   **Discrepancy Description:** Neither the Mic activation bullet nor Story 15 points to the open-mic privacy-scope caveat in Risks & Mitigations — the caveat is disconnected from the decision point it bears on.
*   ***AI Suggestion:*** PROPOSE FIX
*   ***Proposed Edit:*** Add a short cross-reference from the Mic activation bullet to the Open-mic/VAD privacy-scope risk entry.

### Issue 11 [`egm-structural`] — Severity: Nit
*   **Affected Scope:** Internal cross-section pointers (`structural-5-11`)
*   ***AI Suggestion:*** DECLINE — reviewer explicitly states "no action required"; bold inline labels aren't native link anchors, and comprehension isn't affected.

### Issue 12 [`egm-structural`] — Severity: Nit
*   **Affected Scope:** "Solution & Proposed Architecture" heading (`structural-5-12`)
*   ***AI Suggestion:*** DECLINE — reviewer explicitly states "no action required"; content coverage is adequate.

### Issue 13 [`egm-style`] — Severity: Nit
*   **Affected Scope:** Capture gate bullet, first sentence (`style-5-13`)
*   ***AI Suggestion:*** PROPOSE FIX — split the overloaded first sentence into 2-3 shorter sentences.

### Issue 14 [`egm-style`] — Severity: Nit
*   **Affected Scope:** "live/open-mic mode" vs. "live/open-mic" (`style-5-14`)
*   ***AI Suggestion:*** PROPOSE FIX — align on "live/open-mic mode" everywhere.

### Issue 15 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Source-of-truth line (`design-5-15`)
*   ***AI Suggestion:*** PROPOSE FIX — note that #12 was a stray duplicate issue, closed, not part of the tracked range.

### Issue 16 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Process split bullet (`design-5-16`)
*   ***AI Suggestion:*** PROPOSE FIX — clarify settings UI is a third element alongside, not part of, the two-part glossary concept.

### Issue 17 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Cadence defaults vs. Capture gate (`design-5-17`)
*   ***AI Suggestion:*** PROPOSE FIX — add one sentence stating the glance timer keeps firing on its interval regardless of focus state; a non-allowlisted focus simply yields a `glance_result: blocked` reply.

### Issue 18 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Cadence defaults (`design-5-18`)
*   ***AI Suggestion:*** PROPOSE FIX — note explicitly that no user-facing feedback exists for a dropped `settings_update` in v0.

### Issue 19 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Capture gate bullet, ADR 0004 tracking note (`design-5-19`)
*   ***AI Suggestion:*** PROPOSE FIX — reword to avoid implying implementation hasn't started, since tracked tickets already exist.

### Issue 20 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Testing Decisions vs. Problem Statement (`design-5-20`)
*   ***AI Suggestion:*** PROPOSE FIX — add a brief note that the subjective v0 validation bar is assessed informally by dogfooding, not a scripted test.

### Issue 21 [`egm-design`] — Severity: Nit
*   **Affected Scope:** Floating icon bullet (`design-5-21`)
*   ***AI Suggestion:*** PROPOSE FIX — add a short clause noting the two state inputs' visual relationship (combined vs. separate indicators) is deferred to implementation.
