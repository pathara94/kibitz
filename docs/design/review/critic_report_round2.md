# Critic Review Report — Round 2

**Status:** pending — findings not yet triaged/applied.

**Target:** `docs/design/kibitz-v0-spec.md` (`full file`, lines 1-101)
**Round:** 2 (post Round-1 fix of 18 prior findings; this pass re-audits the full document fresh and checks whether those fixes held)
**Reviewers:** egm-design (Design Critic, `feature-spec-standard`), egm-structural (Structural, `feature-spec-standard`), egm-style (no standard mapped)

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` | completed |
| `egm-structural` | completed |
| `egm-style` | completed |

## Spot-Check Notes on Round-1 Fixes (from reviewers)

* **egm-design:** confirms the Round-1 fixes held — Gemini free-tier quota uncertainty is now openly flagged as unverified (line 78), the Wispr Flow STT claim is hedged to "its published API docs describe" (line 54), the capture-gate-in-Shell decision is explicitly called out as a deviation from ADR 0001 rather than silently contradicting it (line 48), and no Glossary-banned terms (whitelist, poll, scan, backend, frontend, debounce, throttle, evaluate/classify for Judge) appear in body text.
* **egm-structural:** heading hierarchy (no skipped levels), relative links in "Further Notes," the Alternatives Considered section, and the Risks & Mitigations section all hold up structurally. No regression found in these areas.
* **egm-style:** no blanket/unsourced hedging, unverifiable capability claims, or leftover hyperbole/buzzwords found anywhere; the two previously-flagged caveats (Gemini rate-limit note, Wispr Flow note) are both well-calibrated (classified KEEP).

No finding below was independently converged on by more than one reviewer this round — each of the three lenses surfaced a distinct set of issues with no overlap in underlying substance.

## Prioritized Findings (Blockers -> Major -> Nits)

### Issue 1 [`egm-design`] — Severity: Blocker
* **Affected Scope:** Lines 48, 63-64 (Capture gate bullet; Testing Decisions "Shell seam")
* **Discrepancy Description:** The product's core safety property — "never capture while a non-allowlisted app is focused" (Problem Statement line 7, Goals line 85, Story 1 line 17) — rests on a single, unguarded check-then-act sequence in the Shell: read focused app/URL → decide allow/deny → call `ScreenCaptureKit`. The Brain explicitly "does not re-validate allowlist membership — it trusts its input" (line 48), so there is no defense-in-depth. The Testing Decisions section further excludes the real integration point from coverage: "Real `ScreenCaptureKit`, AppleScript calls, `CGEventTap`, and TTS/STT playback are treated as thin, untested OS glue around this seam" (line 64) — only the allowlist-matching predicate is tested in isolation, not the actual check→capture sequence where a TOCTOU race could occur (e.g., the AppleScript active-tab check passes for an allowlisted domain, the user switches tabs/focus in the brief window before `ScreenCaptureKit` snapshots, and the captured frame reflects different, non-allowlisted content than what was checked).
* **Rationale & Recommendation:** The standard's "Risks & Limits" requirement is not met for this failure mode — it is neither identified nor mitigated, despite being the single highest-stakes guarantee in the document. Either (a) add a Risks & Mitigations entry acknowledging and bounding this race (e.g., re-check focus/URL immediately before and after capture, discard mismatches), or (b) extend the Shell-seam test plan to cover the actual check→capture integration path, not just the predicate.

### Issue 2 [`egm-design`] — Severity: Major
* **Affected Scope:** Line 48 (Capture gate bullet) vs. ADR 0001 (`docs/adr/0001-shell-brain-split.md`)
* **Discrepancy Description:** ADR 0001 frames the Brain as owning "the allowlist" conceptually; this spec overrides that by moving the actual allow/deny decision into the Shell, calling this "a clarification beyond ADR 0001's framing." This is candid, but it is a real architectural reversal of a ratified ADR, left unreconciled. It is unclear whether the Brain still consumes the YAML file for any purpose (status display, future memory) or has no allowlist awareness at all.
* **Rationale & Recommendation:** A future reader consulting ADR 0001 alone gets the wrong mental model. Either amend ADR 0001 to reflect the revised ownership split, or add a short superseding ADR (e.g., 0004) documenting the change and its rationale, with this spec referencing it instead of describing the override inline.

### Issue 3 [`egm-design`] — Severity: Major
* **Affected Scope:** Lines 36 (Story 20), 55 (Floating icon bullet), GLOSSARY.md "Glance" definition
* **Discrepancy Description:** Story 20 frames the status indicator as reflecting "the most recent glance attempt." The Implementation Decisions bullet instead says the icon updates "after every gate evaluation (whether or not the glance interval actually fired)" (line 55) — implying gate evaluation is a distinct, more frequent event than a glance. Neither the spec nor the Glossary defines what triggers a "gate evaluation" when it isn't tied to the glance interval, nor reconciles "glance attempt" vs. "gate evaluation" vs. the Glossary's "Glance" (which by definition only occurs once a screenshot is actually taken — already past the gate).
* **Rationale & Recommendation:** Pick one term and define its trigger precisely (e.g., "a gate evaluation runs on every focused-app/URL change event, independent of the randomized glance timer"), and either fold "glance attempt" into the Glossary or replace it with the chosen term throughout.

### Issue 4 [`egm-design`] — Severity: Major
* **Affected Scope:** Line 53 (Mic activation bullet); Risks & Mitigations section (lines 76-79, absence)
* **Discrepancy Description:** The default mic-activation mode depends on "user-side setup to disable macOS's own double-Fn dictation binding" — an external, manual, OS-level configuration step with no detection or fallback described. If the user hasn't done this, or a macOS update silently restores the system binding, double-tap-Fn would trigger Apple's dictation instead of (or alongside) kibitz, with no stated way for the app to detect or warn about this conflict.
* **Rationale & Recommendation:** This is a plausible, concrete failure mode absent from Risks & Mitigations. Add a risk entry covering this dependency, and specify Shell behavior if the `CGEventTap` isn't receiving expected events (e.g., a settings-UI warning), or at minimum note it as an accepted/undetected risk.

### Issue 5 [`egm-design`] — Severity: Major
* **Affected Scope:** Line 78 (Provider quota risk)
* **Discrepancy Description:** Two compounding gaps: (a) "backs off the next interval" has no defined algorithm — no magnitude, cap, or reset condition — so it's unclear whether this is a one-time delay or could compound toward effectively disabling the Brain for the rest of a session under sustained quota exhaustion (likely, since free-tier quotas are typically daily). (b) A provider error is mapped to the same `silence` outcome as "the judge genuinely found nothing worth saying," so a sustained quota/outage failure is indistinguishable from normal, healthy operation to the user.
* **Rationale & Recommendation:** Given the POC's success bar is subjective ("missing an obviously teachable moment," line 9), this failure mode directly undermines the ability to tell whether a quiet session is a success or a silent outage. Define a concrete backoff policy (bound and reset condition), and distinguish "provider error" from "judged silence" internally so the status indicator or chat bubble can surface it (e.g., "kibitz is having trouble reaching its provider").

### Issue 6 [`egm-design`] — Severity: Major
* **Affected Scope:** Risks & Mitigations section (lines 76-79, absence); Problem Statement line 7
* **Discrepancy Description:** The Problem Statement's privacy promise is framed entirely around capture scope ("strictly limited to the handful of apps and sites"), but the spec never addresses what happens to a screenshot once captured and sent to a third-party LLM provider (Gemini Flash free tier, with Anthropic/OpenAI as swap targets) — no mention of provider data retention, training-use opt-out, or data-minimization before transmission.
* **Rationale & Recommendation:** Add a risk entry covering third-party data handling: state the assumed provider data-retention/training posture (or that it's unverified), and whether any redaction/minimization is planned before transmission.

### Issue 7 [`egm-structural`] — Severity: Major
* **Affected Scope:** "Goals & Non-Goals" (lines 81-96) placed after "Risks & Mitigations" (lines 74-80), near the end of the document, just before "Further Notes."
* **Discrepancy Description:** The standard's own enumeration order is Problem Statement → Goals & Non-Goals → Proposed Architecture → Alternatives Considered → Risks & Mitigations — Goals & Non-Goals is meant to bound scope early. In this document, a fresh reader encounters the full architecture description, all 27 user stories, every implementation and testing decision, and the alternatives/risks analysis before ever learning what the feature will and will not deliver.
* **Rationale & Recommendation:** This is a navigability/symmetry problem for the standard's "fresh AI session" reader test, and requires moving the section (not just wording edits) — the kind of fix Round 1's content-level pass would not have caught. Move "Goals & Non-Goals" to immediately follow "Problem Statement."

### Issue 8 [`egm-structural`] — Severity: Major
* **Affected Scope:** Lines 47, 49, 72, 79, 91 vs. line 100 (ADR cross-references)
* **Discrepancy Description:** ADR 0001/0002/0003 are referenced as plain, unlinked text five separate times throughout the body — "(ADR 0001)" (line 47), "(ADR 0003)" (line 49), "(ADR 0002)" (line 72), "(ADR 0003)" (line 79), "(ADR 0002)" (line 91) — while the same three ADRs get proper markdown hyperlinks only once, in "Further Notes" (line 100). A reader hitting any of the five inline mentions has no way to jump to the source without scrolling to the end.
* **Rationale & Recommendation:** Link Compliance Gap — the same referenced artifact is styled two different ways in the same document. Either make all inline ADR mentions links, or make none (with a single consolidated references section); the current mixed approach is structurally inconsistent.

### Issue 9 [`egm-design`] — Severity: Nit
* **Affected Scope:** Line 48 (Capture gate bullet)
* **Discrepancy Description:** The stated mitigation (window-capture mode, never full display) only prevents cross-app leakage from overlapping windows/notifications. It does not address incidental sensitive content within an allowlisted page/window itself (e.g., a logged-in email address in browser chrome, a notification banner inside the allowlisted app, or ads on leetcode.com).
* **Rationale & Recommendation:** Either explicitly scope the mitigation's claim ("mitigates cross-app leakage only, not incidental content within an allowlisted window") or note it as an accepted residual risk.

### Issue 10 [`egm-design`] — Severity: Nit
* **Affected Scope:** Line 68 (Alternatives Considered, first bullet)
* **Discrepancy Description:** "4-outcome judge taxonomy vs. a continuous confidence score — discrete outcomes are simpler to test and voice" is thinner than the other Alternatives entries; it doesn't name the concrete trade-off being avoided (e.g., threshold-tuning difficulty, loss of nuance, awkward mapping of a continuous score to spoken output).
* **Rationale & Recommendation:** One added clause naming the specific cost of the confidence-score approach would bring this in line with the standard's "concrete technical or scope trade-off" bar and the rigor of the spec's other Alternatives entries.

### Issue 11 [`egm-design`] — Severity: Nit
* **Affected Scope:** Line 70 (Alternatives Considered, mic-activation bullet)
* **Discrepancy Description:** "All three mic-activation modes vs. shipping only the default — kept because..." is ambiguously worded: it's unclear on a skim which option was "kept" (the chosen one, "all three") versus rejected ("only the default").
* **Rationale & Recommendation:** Reword to lead with the rejected option, e.g., "Shipping only the default mode — rejected because the added cost of the other two (a `CGEventTap` variant, a VAD toggle) is small relative to the value of letting the user pick what's reliable on their machine."

### Issue 12 [`egm-design`] — Severity: Nit
* **Affected Scope:** Line 50 (Allowlist format bullet)
* **Discrepancy Description:** The v0 allowlist example hardcodes a specific personal Claude artifact path (`/artifact/QEAhokRZbVRuVqmuLqJDeH`) as a permanent spec example. This is fragile (the artifact could be renamed/deleted, orphaning the example) and borderline exposes what could be considered the user's private project reference in a document that may be shared/reviewed more broadly than the user's own machine.
* **Rationale & Recommendation:** Either generalize the example (e.g., "`claude.ai` scoped to a specific interview-prep Project's URL path") or confirm this ID is intended to be durable and non-sensitive before leaving it as a concrete literal.

### Issue 13 [`egm-structural`] — Severity: Nit
* **Affected Scope:** Heading "Solution & Proposed Architecture" (line 11) vs. "Implementation Decisions" (line 45)
* **Discrepancy Description:** The standard's required header is "Proposed Architecture" (component layout, data flows, ecosystem integration). Here it is merged into "Solution & Proposed Architecture" and given only a single thin paragraph (line 13), while the substantive architectural decisions — process split, capture-gate placement, IPC transport/format, allowlist schema — sit under a separately-named "Implementation Decisions" heading.
* **Rationale & Recommendation:** A fresh reader looking for "the architecture" per the standard's blueprint has to also know to check "Implementation Decisions." Not blocking, but a structural seam that doesn't cleanly map to the blueprint's named section.

### Issue 14 [`egm-structural`] — Severity: Nit
* **Affected Scope:** "Implementation Decisions" bullets, lines 47-49
* **Discrepancy Description:** Every bullet in this list (and in Testing Decisions and Risks & Mitigations) uses a consistent "**Bold Label:** description" pattern. The second bullet, "**Capture gate lives in the Shell, not the Brain.** This is a clarification...", instead bolds a complete sentence ending in a period. The third bullet, "**Active browser URL detection via AppleScript (ADR 0003)**, not a browser extension — ...", bolds a phrase followed by a comma, not a colon.
* **Rationale & Recommendation:** These two bullets break the otherwise-consistent lead-in formatting established by every other bullet in this section and the two other decision-style sections of the document. Normalize to the "**Label:** description" pattern.

### Issue 15 [`egm-structural`] — Severity: Nit
* **Affected Scope:** "Goals & Non-Goals" (lines 81-96), sub-labels "**Goals:**" (line 83) and "**Non-Goals:**" (line 89)
* **Discrepancy Description:** These are the only place in the document where a bold inline label is used purely as a group/section divider, as opposed to the per-bullet-item lead-in pattern used everywhere else (Implementation Decisions, Risks & Mitigations).
* **Rationale & Recommendation:** A minor inconsistency in how sub-structure is expressed — worth either promoting to true H3 subheadings or confirming this is intentional house style; as-is it's a one-off pattern not mirrored elsewhere in the document.

### Issue 16 [`egm-style`] — Severity: Nit
* **Affected Scope:** User Story 21, line 37 ("I want kibitz's LLM backend to be provider-agnostic...")
* **Discrepancy Description:** Terminology inconsistency / synonym redundancy. Every other reference in the document uses "LLM provider" (lines 47, 56: "all LLM provider calls," "LLM provider abstraction"). GLOSSARY.md lists "backend" as a term to avoid (reserved to prevent confusion with "Brain"). Story 21 is the sole instance of "LLM backend."
* **Rationale & Recommendation:** Change to "LLM provider" for internal consistency and to stay clear of the glossary's avoided term.

### Issue 17 [`egm-style`] — Severity: Nit
* **Affected Scope:** Implementation Decisions, "Floating icon status indicator" bullet, line 55 ("...giving a continuously-visible, real-time confirmation that the gate is doing its job.")
* **Discrepancy Description:** Two issues in one clause: (a) "doing its job" is a colloquial, anthropomorphizing idiom that breaks from the document's otherwise dry, direct register; (b) "continuously-visible" and "real-time" are near-synonymous qualifiers both asserting "always current" — mild redundancy.
* **Rationale & Recommendation:** CALIBRATE/simplify: "...giving a continuous, real-time indication of the gate's decision," dropping the idiom.

### Issue 18 [`egm-style`] — Severity: Nit
* **Affected Scope:** Implementation Decisions, "Floating icon status indicator (new)" bullet heading, line 55
* **Discrepancy Description:** The parenthetical "(new)" tags this bullet relative to an unstated baseline — no other bullet in the document carries a similar marker, and the document gives the reader no visible "before" state (the cited source of truth is a GitHub issue, not a prior spec draft).
* **Rationale & Recommendation:** Reads as drafting residue rather than information a reader of the finished spec can act on. DROP "(new)," or if it must stay, state explicitly what it is new relative to.

### Issue 19 [`egm-style`] — Severity: Nit
* **Affected Scope:** Risks & Mitigations, "Browser scripting-dictionary fragility" bullet, line 79
* **Discrepancy Description:** Synonym/word redundancy — "per-browser" appears twice in one short bullet ("...could break active-tab detection per-browser; treated as a per-browser maintenance cost..."), with "browser" appearing a third time in the bullet label.
* **Rationale & Recommendation:** Consolidate, e.g.: "scripting-dictionary changes could break active-tab detection in any one browser; treated as a per-browser maintenance cost, not a blocker."

### Issue 20 [`egm-style`] — Severity: Nit
* **Affected Scope:** Implementation Decisions, "Voice I/O" bullet, line 54
* **Discrepancy Description:** The parenthetical "(Wispr Flow for STT — its published API docs describe a developer API/WebSocket SDK; a cloud TTS voice for output)" nests an em-dash aside and a semicolon-separated second item inside a single parenthetical, forcing the reader to disentangle two unrelated future swap targets (STT candidate, TTS candidate) in one dense clause.
* **Rationale & Recommendation:** Split into two clauses, e.g.: "Designed to be swappable later without changing the Brain: Wispr Flow for STT (its published API docs describe a developer API/WebSocket SDK) or a cloud TTS voice for output."

### Issue 21 [`egm-style`] — Severity: Nit
* **Affected Scope:** Problem Statement, line 7 ("...with a clear way to see it's actually honoring that limit.")
* **Discrepancy Description:** Filler word — "actually" is an intensifier that adds no verifiable content.
* **Rationale & Recommendation:** DROP: "...to see it's honoring that limit" reads identically and more directly.

### Issue 22 [`egm-style`] — Severity: Nit
* **Affected Scope:** Goals, bullet 4, line 87 ("Keep the Brain/Shell split clean enough that OS-specific concerns never leak into the portable orchestration logic.")
* **Discrepancy Description:** Subjective quality judgment layered on an already-measurable criterion. "Clean enough" is an unquantified quality adjective; the back half of the same sentence already supplies the real, testable bar ("OS-specific concerns never leak into the portable orchestration logic"), making "clean enough that" a vestigial qualifier.
* **Rationale & Recommendation:** CALIBRATE: drop the subjective qualifier and state the goal directly, e.g., "Keep OS-specific concerns entirely out of the portable orchestration logic."

### Issue 23 [`egm-style`] — Severity: Nit
* **Affected Scope:** Implementation Decisions, "Cadence defaults" bullet, line 52 (quoted phrase "don't nag while thinking")
* **Discrepancy Description:** Minor tonal inconsistency — quoting an informal maxim as if citing a defined term sits oddly against the otherwise dry technical phrasing used throughout the rest of the bullet and document.
* **Rationale & Recommendation:** RELOCATE/optional — the phrase does usefully tie the mechanism back to the Problem Statement's "nag" concern, so this is borderline and low priority; KEEP if traceability to the Problem Statement is valued over strict register consistency, otherwise rephrase without the quotation marks.
