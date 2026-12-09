# Critic Review Report

**Target:** `docs/design/kibitz-v0-spec.md` (full file, lines 1-103)
**Round:** 3
**Reviewers:** egm-design (Design Critic, `feature-spec-standard`), egm-structural (Structural, `feature-spec-standard`), egm-style (no standard mapped)

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` | completed |
| `egm-structural` | completed |
| `egm-style` | completed |

## Prioritized Findings (Blockers -> Major -> Nits)

> Note on convergence: Findings 1 and 2 below were raised independently by two different reviewer lenses (`egm-design` and `egm-style`), each flagging a distinct textual contradiction inside the same tightly-coupled cluster of lines (67-68, 71) governing glance/cooldown mechanics. The specific sentence pairs they cite differ, but both conclude the same region of the spec is internally inconsistent about when glances occur and what "cooldown" suppresses — a convergent signal that this cluster needs a coordinated rewrite, not two independent patches.

### Floating icon gate-evaluation / capture equivalence contradiction - Severity: Blocker
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 71 (cross-referenced against line 68, User Story 7 / line 39, GLOSSARY.md "Glance")
* **Discrepancy Description:** Line 71 states a gate evaluation "runs on every focused-app/URL change event, independent of and more frequent than the randomized glance timer," then immediately states "A gate evaluation that results in a capture is a Glance." Read literally, this implies every allowed focus/URL-change event can produce a capture — but the doc elsewhere insists captures happen only on the randomized ~2-8 minute glance timer (line 68; User Story 7; GLOSSARY.md: "Glances happen on a randomized interval"). The sentence conflates two distinct trigger mechanisms (frequent focus-change checks vs. the infrequent timer) under one term and then asserts a capture-equivalence that only holds for one of them.
* **Rationale & Recommendation:** If every focus-change event can capture, the cost/quota risk in the Provider quota risk bullet (line 94) understates risk by an order of magnitude (e.g., alt-tabbing between allowlisted windows would spike LLM calls); if focus-change evaluations never capture, the "results in a capture is a Glance" clause needs to be scoped explicitly to the timer-triggered evaluation only. Split into two named mechanisms: (1) an icon-refresh gate evaluation (focus/URL-change-triggered, never captures, UI-only) and (2) a glance-time gate evaluation (timer-triggered, capture-gating, can become a Glance). This text was introduced by a Round 2 fix (to resolve a prior ambiguity about "glance attempt") and appears to be a new regression from that fix, not a pre-existing issue re-flagged.

### Cooldown vs. glance-timer contradiction - Severity: Blocker
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Lines 67-68 ("Judge outcome taxonomy" and "Cadence defaults" bullets), cross-referenced against GLOSSARY.md's "Cooldown" entry
* **Discrepancy Description:** Line 67 says a `question` outcome "waits for a reply before another glance can result in speech" — implying glances continue during cooldown, just without speaking. Line 68 says "While in cooldown, the glance timer is paused entirely — no glances are taken or judged" — implying glancing is suspended outright. These describe mutually exclusive mechanics for the same state. The GLOSSARY.md "Cooldown" definition the spec itself cites as source of truth ("The quiet period after kibitz speaks, during which it won't speak again until you reply or a timeout passes") is a pure speech-suppression definition, consistent with line 67, not with line 68's glance-suspension claim. Unlike the Capture-gate bullet (line 64), which explicitly flags itself as superseding ADR 0001, nothing here flags line 68 as an intentional override of the GLOSSARY's Cooldown definition, so a reader cannot tell whether this is a deliberate behavior change or an unreconciled edit.
* **Rationale & Recommendation:** Pick one model and make both bullets (and, if intentional, the GLOSSARY) agree. If "glance timer paused entirely" is the intended v0 behavior, reword line 67 to match (e.g., "a `question` outcome enters cooldown — see Cadence defaults — during which no further glances occur until a reply or timeout ends it") and flag the GLOSSARY Cooldown definition as superseded, the way the Capture-gate bullet does for ADR 0001.

### Floating icon "no Brain round-trip" claim contradicted by provider-health surfacing - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 71 vs. line 94 (Risks & Mitigations, "Provider quota risk")
* **Discrepancy Description:** Line 71 states "This is a Shell-local concern; it does not require a Brain round-trip." Line 94 states "a provider error is tracked distinctly from a judged silence, so the floating icon's status can surface 'provider unreachable' separately from normal quiet operation." A provider error is known only to the Brain (it owns all LLM provider calls per line 63). For the icon to ever show "provider unreachable," the Brain must push that state to the Shell over IPC — exactly the round-trip line 71 says is unnecessary.
* **Rationale & Recommendation:** Either the icon has two independent state sources (gate decision from Shell, provider health from Brain) and line 71's blanket claim is wrong, or the provider-unreachable surfacing in line 94 is unimplemented by the architecture as specified. State explicitly that the icon has two state inputs — a Shell-local gate state (no round-trip) and a Brain-sourced provider-health state (pushed over the existing socket) — and name the message that carries the latter.

### Capture-gate ownership change not reconciled with GLOSSARY.md - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 64 vs. GLOSSARY.md "Brain" entry
* **Discrepancy Description:** Line 64 explicitly flags that moving the allow/deny decision into the Shell "supersedes ADR 0001's original Brain-owned allowlist framing" and calls for a future ADR 0004 — but GLOSSARY.md's "Brain" entry still states the Brain owns the allowlist as one of its defining responsibilities. The same conflict that was reconciled against ADR 0001 was not reconciled against GLOSSARY.md, even though Further Notes (line 103) cites GLOSSARY.md as the authoritative vocabulary source and line 64 declares this spec "the authoritative statement of where allowlist enforcement lives" until ADR 0004 exists.
* **Rationale & Recommendation:** Add a line noting the GLOSSARY.md Brain/Allowlist entries are pending an update alongside ADR 0004, or update the glossary directly as part of this spec's land, so a reader starting from the glossary (the standard's "fresh reader" baseline) doesn't get the wrong mental model.

### Capture-gate relocation undermines the portability goal; not evaluated as an alternative - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 64 vs. Goals (line 17), User Story 26 (line 58), Alternatives Considered (lines 82-88)
* **Discrepancy Description:** Goals state the design should "Keep OS-specific concerns entirely out of the portable orchestration logic," and User Story 26 promises a future Windows/Linux port "only requires a new Shell implementing the same IPC contract." The Capture-gate decision (line 64) moves YAML parsing and allowlist matching (bundle-ID equality, domain equality, path-prefix matching) — none of which is OS-specific — into the Shell, meaning every future Shell port must re-implement a YAML parser and matching predicate rather than reusing portable Brain logic. This real cost is never named as a trade-off, and Alternatives Considered (which lists five other decisions) has no entry for the capture-gate ownership decision itself, despite it being significant enough to warrant a dedicated justification paragraph and a promised follow-up ADR.
* **Rationale & Recommendation:** Add an Alternatives Considered entry for the capture-gate ownership decision (e.g., "Brain retains allowlist ownership; Shell blocks on a synchronous IPC round-trip before every capture — rejected for latency/availability reasons"), and add a line to Risks & Mitigations (or the capture-gate bullet itself) naming the portability-duplication cost as an accepted trade-off.

### No specified data flow for Shell-owned settings reaching Brain-owned parameters - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** User Story 19 (line 51) vs. Process split (line 63) and Cadence defaults (line 68)
* **Discrepancy Description:** User Story 19 says the user tunes "glance interval, cooldown duration, and mic-activation mode" from a Shell-owned settings affordance. Per line 63, the Brain — not the Shell — owns "the glance→judge→speak→cooldown orchestration," which includes glance interval and cooldown duration. Mic-activation mode is Shell-local and needs no cross-process sync, but glance interval and cooldown duration are Brain state that a Shell UI must somehow mutate, and no settings-propagation message is defined anywhere (Implementation Decisions, Testing Decisions, or the IPC description).
* **Rationale & Recommendation:** This is an architecture gap under the standard's "Proposed Architecture: component layout, data flows" requirement for a user-facing feature. Name the IPC message type (e.g., a `settings_update` NDJSON message) or state explicitly that the Brain polls a shared settings file instead of being pushed updates.

### "Fully offline" STT claim is technically unbacked - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 70 ("Voice I/O" bullet)
* **Discrepancy Description:** Line 70 states STT "use[s] native macOS frameworks (Speech framework...) by default, fully offline, no extra API key." Apple's Speech framework does not default to on-device-only recognition — server-based recognition is the default unless the caller explicitly sets `SFSpeechRecognitionRequest.requiresOnDeviceRecognition = true`, and on-device recognition is itself locale/model-limited. This is a faulty assumption about an external system's default behavior.
* **Rationale & Recommendation:** This matters specifically here because the Problem Statement and Allowlist framing pitch strict capture privacy; if STT audio round-trips through Apple's servers by default, that is an undisclosed data flow sitting next to a spec that otherwise calls out third-party data handling as a risk (line 98) for screenshots. Either state explicitly that `requiresOnDeviceRecognition` will be set (and note the locale/model limitation this introduces), or drop "fully offline" and add STT audio handling to Risks & Mitigations alongside the existing third-party-provider-data-handling risk.

### Solution overview states push-to-talk without qualifying the tri-state mic setting - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 29 ("Solution & Proposed Architecture") vs. line 69 ("Mic activation is a tri-state setting") and User Stories 13-15 (lines 45-47)
* **Discrepancy Description:** Line 29 states flatly: "You reply by voice too (push-to-talk), with the transcript always visible." But line 69 and User Story 15 describe mic activation as a tri-state setting, one mode of which is live/open-mic with voice-activity detection — explicitly not push-to-talk (it's always-listening). The Solution overview presents push-to-talk as the interaction model without qualifying it as only the default, misdescribing a mode the spec elsewhere ships in v0.
* **Rationale & Recommendation:** Qualify the overview, e.g. "(push-to-talk by default; configurable, see Implementation Decisions)," or drop the parenthetical from the high-level overview entirely since it's resolved in detail later.

### Floating icon + chat bubble as two elements vs. GLOSSARY/ADR 0001's single "floating chat bubble UI" - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 63 ("floating icon + chat bubble + settings UI"), User Stories 18-20 (lines 50-52) vs. GLOSSARY.md "Shell" entry and ADR 0001
* **Discrepancy Description:** The spec consistently treats "floating icon" and "chat bubble" as two distinct UI elements (the icon carries the allow/deny status indicator and is the settings entry point; the chat bubble carries re-readable text of spoken responses). The baseline GLOSSARY.md ("Shell" entry) and ADR 0001 both describe this as a single collapsed concept: "the floating chat bubble UI." A reader starting from the GLOSSARY/ADR baseline (the project's stated vocabulary source per line 103) would reasonably expect one widget, not two co-existing ones with different responsibilities.
* **Rationale & Recommendation:** Either reconcile the GLOSSARY/ADR 0001 wording to acknowledge the icon/bubble split, or clarify in the spec that "floating icon" and "chat bubble" are two faces of the same UI element the glossary calls "the floating chat bubble UI."

### Goals/Non-Goals heading-to-list spacing inconsistency - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Lines 13-14 and 19-20 (`### Goals` / `### Non-Goals` headings)
* **Discrepancy Description:** These two H3 headings are immediately followed by their bullet list with no blank line, while every other heading-to-list transition in the document (e.g. `## Implementation Decisions`, `## Alternatives Considered`, `## Risks & Mitigations`, `## Further Notes`, `## User Stories`) has a blank line between the heading and the first list item.
* **Rationale & Recommendation:** Cosmetic inconsistency against the document's own established spacing convention; does not break rendering but is a symmetry violation. Add a blank line after `### Goals` and `### Non-Goals` to match the rest of the document.

### Inconsistent GLOSSARY.md reference style - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Line 71 vs. line 103
* **Discrepancy Description:** GLOSSARY.md is referenced twice with two different styles — line 71 as plain, unlinked text "(per GLOSSARY.md)," and line 103 as a proper Markdown link "[GLOSSARY.md](../../GLOSSARY.md)."
* **Rationale & Recommendation:** The same referenced resource should use one consistent link style throughout. Either hyperlink the line 71 reference or make both plain-text citations consistently.

### Title capitalization inconsistent with body's "Shell"/"Brain" terminology - Severity: Nit (convergent)
* **Reviewer Lens:** `egm-structural` and `egm-style` (independently converged on this finding)
* **Affected Scope:** Line 1 (H1 title) vs. body occurrences (e.g. line 29, and throughout Implementation Decisions / Testing Decisions)
* **Discrepancy Description:** The title's parenthetical "(shell + brain POC)" uses lowercase "shell"/"brain," while the body of the spec consistently capitalizes "Shell" and "Brain" as proper component names (e.g. "a native **Shell** (Swift) and a portable **Brain** (Python)," line 29). This is an internal title/body mismatch, independent of the separate (pre-existing, lower-priority) observation that GLOSSARY.md/ADRs lowercase these terms in running prose by their own convention.
* **Rationale & Recommendation:** Capitalize the title to "Shell + Brain POC" for consistency with the document's own established vocabulary convention.

### "Solution & Proposed Architecture" merges two standard-suggested headers - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Line 27 (`## Solution & Proposed Architecture`)
* **Discrepancy Description:** feature-spec-standard.md's example requirement is a dedicated "Proposed Architecture" section; this document merges it with "Solution" under one combined heading rather than giving it its own header.
* **Rationale & Recommendation:** Not a missing-header violation — the content requirement is satisfied, and the section explicitly cross-references Implementation Decisions for "the full architecture breakdown." Flagged only as a minor header-granularity note for a strict template match; reviewer explicitly notes no action is required unless a future standard revision mandates the exact header text.

### Mic-activation gesture naming inconsistently hyphenated - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Lines 45-47, 69, 97
* **Discrepancy Description:** Three different stylings appear for the same two gestures: "double-tap of the Fn key" (line 45) / "double-tap Fn" (line 69) / "double-tap-Fn" (line 97); "long-press of the Fn key" (line 46) / "long-press Fn" (line 69) / "long-press-Fn" (line 97); "live/open-mic mode with voice-activity detection" (line 47) / "live/open-mic with voice-activity detection" (line 69) / "live-mic" (line 97).
* **Rationale & Recommendation:** Pick one canonical form per term (e.g., "double-tap Fn," "long-press Fn," "live/open-mic") and use it consistently; the User Stories section is the most verbose/least consistent of the three occurrences.

### "Unix domain socket" vs. "Unix socket" terminology drift - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Lines 56, 63, 93 ("Unix domain socket") vs. line 88 ("Unix socket")
* **Discrepancy Description:** The same IPC mechanism is named with two different levels of specificity within one document.
* **Rationale & Recommendation:** Standardize on one term throughout; minor but avoidable terminology drift.

### Redundant framing in the Capture-gate bullet - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 64
* **Discrepancy Description:** The bullet opens with "as a clarification beyond ADR 0001's framing of Brain-owned allowlist handling" and closes with "This supersedes ADR 0001's original Brain-owned allowlist framing" — the same fact (this spec changes ADR 0001's ownership framing) is stated twice in one bullet, with inconsistent framing strength ("clarification" vs. "supersedes" are not the same degree of change).
* **Rationale & Recommendation:** State it once, and pick one verb ("supersedes" is more precise given the follow-up-ADR language that follows it) to avoid the reader wondering if these are two different claims.

### Redundant restatement of memory deferral - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Line 20 ("Non-Goals") vs. line 73 ("Implementation Decisions")
* **Discrepancy Description:** Line 20 ("Persistent cross-session memory (deferred to the next slice; design already settled, see Further Notes)") and line 73 ("Memory (not v0): explicitly out of scope for this spec; see Further Notes.") say the same thing with slightly different framing ("design already settled" vs. "explicitly out of scope"), both pointing to the same Further Notes section.
* **Rationale & Recommendation:** Consolidate to one statement to avoid the reader double-checking whether the two are consistent.

### Judge outcome taxonomy bullet omits the cooldown timeout-exit path - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Line 67 vs. line 68
* **Discrepancy Description:** Line 67 ("Judge outcome taxonomy") says a `question` outcome "waits for a reply before another glance can result in speech." Line 68 ("Cadence defaults") correctly states cooldown ends "either a reply is received or ~10 minutes of silence elapses." Line 67's phrasing omits the timeout path, which could mislead a reader who only reads the taxonomy bullet into thinking a `question` outcome cannot be escaped without a reply.
* **Rationale & Recommendation:** Low severity since the fuller, correct statement exists two bullets later, but worth tightening for a document meant to be legible standalone per section. (Related to, but distinct from, the Blocker-level cooldown/glance-timer contradiction flagged above.)

### "Design already settled" overclaims confidence for a deferred, thinly-specified feature - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Non-Goals (line 20), Further Notes (line 102)
* **Discrepancy Description:** Non-Goals asserts persistent memory is deferred because its "design already settled." The Further Notes sketch (one paragraph) does not specify how "something durable crystallizes in conversation" is detected, how retrieval/recall is invoked at glance time, or how this memory store interacts with the privacy/allowlist model (it is explicitly not scoped per-app, meaning it could record facts observed outside any allowlisted context once a session is already in a capture).
* **Rationale & Recommendation:** "Already settled" is stronger than what's shown. Not blocking since it's a non-goal, but soften the phrase or fill in the sketch enough to justify "settled."

