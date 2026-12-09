# Goldfish Review Report — Stage 7 Critic Review, Round 5 (Final)

**Target:** `/Users/pathara_p/github/kibitz/docs/design/kibitz-v0-spec.md` (full file, lines 1-108; no Detailed Implementation Plan section exists)

**Context:** Round 5 of a 5-round cap. Rounds 1-4 fixed 18 + 22 + 18 + 16 findings respectively. Round 4 (zero Blockers, five Majors) specifically named the `glance_request`/`glance_result` handshake, fixed a Floating-icon/Judge vocabulary collision, and added an open-mic/VAD privacy risk disclosure. This round re-verified each of those fixes directly against the current text (not assumed) and audited for anything new or newly introduced.

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` (Design Critic) | completed |
| `egm-structural` (Structural) | completed |
| `egm-style` (Style) | completed |

## Verification of Round 4 Fixes

All three reviewers independently confirmed the three named Round 4 fixes are present and correctly placed in the current text:
- `glance_request`/`glance_result` handshake: named consistently at line 66.
- Floating-icon/Judge vocabulary collision: "Judge" now used exclusively for the vision-LLM outcome step (lines 69, 86, 107); the icon section uses "gate check"/"status indicator" instead.
- Open-mic/VAD privacy disclosure: present as its own bullet in Risks & Mitigations (line 102), correctly located and consistently formatted.

However, the Design and Style reviewers each found that these fixes are incomplete or have left residue — see Majors below, several of which are explicitly framed as "the same class of defect Round 4 was credited with fixing" recurring elsewhere in the document.

No Blockers were found by any reviewer this round.

## Prioritized Findings (Blockers -> Major -> Nits)

### Open-mic/VAD privacy disclosure in unresolved tension with the "hard" privacy-gate Goal - Severity: Major
* **Reviewer Lens:** `egm-design` + `egm-style` (convergent finding — both reviewers independently flagged the same line-16-vs-line-102 contradiction)
* **Affected Scope:** Line 16 (Goals) vs. Line 102 (Risks & Mitigations) vs. Line 71 (all three mic modes, including open-mic, shipped in v0)
* **Discrepancy Description**: The Goals section makes a blanket, unqualified promise: "Enforce a hard, Shell-side privacy gate so only explicitly allowlisted apps/sites are ever captured." Line 71 confirms live/open-mic VAD mode is fully implemented and user-selectable in v0. Line 102 then discloses that whether open-mic audio capture is scoped to allowlisted focus "is not yet specified," treating this as an "open, accepted risk" with only a "candidate fix," not a commitment. "Captured" in the Goal is ambiguous as to whether it covers audio, and the live-mic feature as shipped is in tension with the Goal's plain-language promise.
* **Rationale & Recommendation**: Disclosing the gap as a risk satisfies the standard's letter but doesn't resolve the contradiction with the Goal's own wording. Either narrow Goal line 16 explicitly to screen/visual capture, or commit to gating the open-mic feature behind the same focus-gate as screenshots before it ships enabled (rather than leaving it as an indefinite open risk).

### "push-to-talk" vocabulary contradicts the actual default mic-activation mode - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 31 vs. Line 71
* **Discrepancy Description**: Line 31 (Solution & Proposed Architecture) says replies are "push-to-talk by default." Line 71 (Implementation Decisions) states the default mic-activation mode is double-tap Fn — a toggle/tap gesture, not hold-to-talk (that's closer to the non-default "long-press Fn"). "Push-to-talk" is not a GLOSSARY.md term and appears nowhere else in the document.
* **Rationale & Recommendation**: A fresh reader gets two different defaults depending on which section they read first. Remove "push-to-talk" or replace it with "double-tap Fn" in the Solution section to match Implementation Decisions exactly.

### Default mic-activation mode's stop condition is unspecified - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 71 (Mic activation bullet)
* **Discrepancy Description**: Double-tap Fn is described as starting listening, but nothing specifies how listening ends in that mode. Long-press is self-terminating (release) and live/open-mic is self-terminating (VAD), but the chosen default mode's termination behavior is the one left undefined.
* **Rationale & Recommendation**: This is a functional gap in the spec for its own default UX path. Specify the stop condition for double-tap Fn (e.g., a second double-tap, a silence/VAD cutoff, or a fixed max duration).

### "Silence" is an overloaded, colliding term - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Lines 69-70 (Judge outcome taxonomy; Cadence defaults)
* **Discrepancy Description**: `silence` is the Judge-outcome name (line 69). Cadence defaults reuses the identical word for an unrelated concept: "Cooldown lasts until... ~10 minutes of silence elapses" (line 70), meaning "no user reply," not "a judged-silence outcome" — note cooldown pauses the glance timer entirely, so no Judge outcomes of any kind can occur during cooldown. The document elsewhere shows awareness of this risk, deliberately using "normal quiet operation" instead of "silence" in the Provider quota risk paragraph (line 97) to avoid exactly this collision, but didn't apply the same care to Cadence defaults.
* **Rationale & Recommendation**: Given Round 4 treated an analogous vocabulary collision (Floating-icon/Judge) as a Major fix, this recurrence should be held to the same bar. Recommend "~10 minutes without a reply" instead of "~10 minutes of silence."

### Shell<->Brain IPC message taxonomy is still incomplete - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Lines 65-73 (Capture gate, Cadence defaults, Floating icon status indicator bullets)
* **Discrepancy Description**: Round 4 named `glance_request`/`glance_result` (line 66), and the current text also names `settings_update` (line 70) and `provider_status` (line 73). But the two messages carrying the core interaction loop — the Brain's spoken-output command to the Shell (acknowledgement/advice/question text + outcome type) and the Shell's user-reply-transcript message back to the Brain (which clears cooldown, per line 70) — are never named or given a message shape anywhere.
* **Rationale & Recommendation**: User Story 24 explicitly asks for a protocol "simple to inspect and debug by hand" (line 58); naming three peripheral/administrative messages while leaving the two highest-traffic ones unspecified is an inconsistent, incomplete application of the Round 4 naming fix. Name both messages and give them a shape consistent with the others.

### OS permission dependency risk omits Microphone/Speech-Recognition permissions - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 95 (Risks & Mitigations, "OS permission dependency")
* **Discrepancy Description**: The risk and its fail-closed mitigation cover only "Screen Recording and Accessibility permissions... before every capture/hotkey attempt." Voice input is a stated v0 Goal (line 17), and Speech-framework/mic access requires separate macOS Microphone and Speech-Recognition permissions that can be independently revoked. Neither is mentioned; the mitigation ("no capture, no hotkey interception") doesn't cover "no mic recording."
* **Rationale & Recommendation**: Extend the fail-closed behavior and this risk entry explicitly to mic/speech permissions, which can fail independently of screen-recording/accessibility.

### No Brain-process-crash / single-point-of-failure risk or mitigation - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Risks & Mitigations section as a whole (lines 93-103); also lines 73, 97
* **Discrepancy Description**: The icon shows a Shell-local gate state and a Brain-pushed provider-health state (line 73) that surfaces "provider unreachable" only when the Brain detects a provider error (line 97). Nothing addresses what happens if the Brain process itself crashes or isn't running — there is no supervision/restart mechanism and no distinct icon state distinguishing "Brain is dead, no glances are happening at all" from "everything is quiet because nothing judged noteworthy."
* **Rationale & Recommendation**: User Story 20 promises the icon lets the user "visually confirm kibitz is honoring the allowlist" — a dead Brain producing an identical idle icon state is a currently undisclosed risk. This is a standard-compliance gap (missing risk), not a design preference; add a Brain-liveness risk/mitigation entry.

### Floating-icon bullet misattributes the gate-check action to the Brain-owned glance timer - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 73 vs. Line 66
* **Discrepancy Description**: Line 73 states: "Separately, the randomized glance timer periodically runs its own gate check that, if allowed, does trigger a capture." Line 66 establishes the timer is Brain-owned ("The Brain's orchestration module owns the randomized glance-interval timer") while being emphatic that the allow/deny gate check executes only in the Shell ("lives in the Shell, not the Brain"; "must execute in the Shell"; "the Brain does not re-validate allowlist membership itself"). Read literally, line 73 implies the Brain-owned timer performs the gate check itself.
* **Rationale & Recommendation**: Shell-side-only gating is the single most emphasized architectural guarantee in the document; a looser restatement elsewhere that contradicts it could mislead an implementer who reads only this bullet. CALIBRATE: reword to attribute the check to the Shell (triggered by the timer's `glance_request`), not to the timer itself.

### "Gate check" term reused, undifferentiated, for two operationally distinct checks - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 73 (Floating icon status indicator bullet)
* **Discrepancy Description**: "Gate check" is used for both (a) the UI-only check on every focus/URL change that "never triggers a capture," and (b) the glance-timer-triggered check that, if allowed, "does trigger a capture." The two are distinguished only by surrounding prose ("UI-only" / "its own"), not by distinct nomenclature.
* **Rationale & Recommendation**: This is the same class of vocabulary-collision risk the Round 4 Floating-icon/Judge fix was meant to retire, reintroduced in the very bullet that was rewritten for that fix. Recommend distinct names (e.g., "icon-refresh check" vs. "capture gate check").

### Open-mic privacy caveat not relocated to the mic-activation decision point - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 71 (Mic activation bullet) / User Story 15 vs. Line 102 (Open-mic/VAD privacy scope risk)
* **Discrepancy Description**: The Mic activation bullet states flatly "All three are implemented in v0, selectable from the settings UI," with no pointer to the unresolved privacy-gating question for live/open-mic mode. User Story 15 frames the only trade-off as explicit-activation-vs-convenience, not privacy scope. The actual caveat — that open-mic's scoping to the allowlist focus-gate "is not yet specified" — lives only in Risks & Mitigations, disconnected from both places a reader encounters the decision to enable the feature.
* **Rationale & Recommendation**: Per the Defensive Caveats vector, an operational caveat belongs at the exact step where a reader makes the choice it bears on. RELOCATE: add a cross-reference from the Mic activation bullet (and/or Story 15) to the Open-mic/VAD privacy-scope risk.

### Internal cross-section pointers lack markdown links, unlike external references - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Lines 31, 66, 69, 70, 73, 91, 97 (e.g., "see Implementation Decisions, below"; "(see Alternatives Considered)"; "per the Provider quota risk mitigation below"; "named in Capture gate, above")
* **Discrepancy Description**: These internal pointers to other sections or sibling bold-labeled bullets are plain prose with no markdown link/anchor, while every external reference in the document (ADRs, GLOSSARY.md) is a proper `[text](path)` link.
* **Rationale & Recommendation**: Low-severity/cosmetic — the referenced labels are bold inline bullet labels, not headings, so they lack a native anchor without restructuring. Does not affect comprehension since targets are easy to locate by text search; no action required.

### "Solution & Proposed Architecture" heading doesn't exactly mirror the standard's section name - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Line 29, `## Solution & Proposed Architecture`
* **Discrepancy Description**: The standard's canonical requirement is a section named "Proposed Architecture." The current heading satisfies this by containing that exact phrase as a suffix, unlike "Problem Statement," "Goals & Non-Goals," "Alternatives Considered," and "Risks & Mitigations," which are all verbatim matches to the standard.
* **Rationale & Recommendation**: Flagged only for template-purity completeness; content coverage is adequate and no action is required.

### Capture-gate bullet's first sentence is overloaded - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 66, first sentence ("This supersedes ADR 0001's original Brain-owned allowlist framing...")
* **Discrepancy Description**: One sentence carries two antecedents, a doubly-nested parenthetical, and a semicolon clause. Content is accurate (verified against ADR 0001 and GLOSSARY.md), but the construction harms readability.
* **Rationale & Recommendation**: Split into 2-3 sentences for clarity.

### Terminology inconsistency: "live/open-mic mode" vs. "live/open-mic" - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 71 vs. Lines 49 and 102
* **Discrepancy Description**: User Story 15 and the Open-mic/VAD privacy-scope risk bullet both say "live/open-mic mode," but the Mic activation Implementation Decision bullet (line 71) drops "mode": "live/open-mic with voice-activity detection."
* **Rationale & Recommendation**: Trivial; align the phrase across all three mentions.

### Ticket range skips a number without explanation - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 3
* **Discrepancy Description**: "tickets: #2-#11, #13" omits #12 with no note on whether that's intentional (e.g., tracking unrelated work) or a typo.
* **Rationale & Recommendation**: Add a brief note on why #12 is excluded, or confirm it's a typo and fix the range.

### "Two parts" phrasing is ambiguous against a three-item list - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 65
* **Discrepancy Description**: "the floating icon + chat bubble + settings UI (two parts of GLOSSARY.md's single 'floating chat bubble UI' concept: an icon... and a bubble...)" — the parenthetical only accounts for 2 of the 3 listed items; settings UI's relationship to the glossary term is left dangling.
* **Rationale & Recommendation**: Minor rewrite to clarify settings UI is a third, separate addition beyond the two-part glossary concept.

### Glance-timer behavior outside allowlisted focus is ambiguous - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 70 vs. Line 66
* **Discrepancy Description**: Line 70 says the randomized interval applies "while an allowlisted context is focused," but line 66's `glance_result: blocked` handling implies the Brain's timer can fire and get blocked regardless of focus state.
* **Rationale & Recommendation**: Add one explicit sentence resolving whether the timer pauses on non-allowlisted focus or keeps firing into blocked results.

### `settings_update` silent-drop has no explicit UI-feedback cross-reference - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 70
* **Discrepancy Description**: On an unreachable Brain, the settings message "is dropped silently — no retry or acknowledgement." The only plausible user-facing signal is the unrelated provider-health icon state (line 73), but the document never states this is the intended feedback path.
* **Rationale & Recommendation**: Add a one-line cross-reference connecting the silent-drop behavior to the provider-health icon state, or note that no feedback exists at all.

### ADR 0004 tracking-issue language may already be stale - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 66
* **Discrepancy Description**: "tracking issue to be filed before implementation begins" — given tickets #2-#11/#13 already exist per the source-of-truth line (line 3), implementation planning appears underway.
* **Rationale & Recommendation**: Confirm/link the actual issue rather than describing it as a future action, or confirm the phrasing is still accurate.

### No validation plan for the Problem Statement's subjective success bar - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Lines 77-82 (Testing Decisions) vs. Line 9 (Problem Statement)
* **Discrepancy Description**: Testing Decisions specifies only unit-test seams (Brain orchestration, Shell allowlist matching); there's no corresponding plan (dogfooding period, logging, acceptance checklist) for how the "runs for a full work session without feeling like a nag" bar will actually be assessed.
* **Rationale & Recommendation**: Consider adding a brief note on how the subjective v0 validation bar will be assessed in practice, even informally.

### Icon's two simultaneous state inputs aren't described visually - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 73
* **Discrepancy Description**: The icon has both a Shell-local gate state and a Brain-pushed provider-health state, but how these two are rendered together (separate indicators vs. one combined state) isn't specified.
* **Rationale & Recommendation**: Add a short clause describing the visual relationship between the two state inputs, even if deferred to implementation.
