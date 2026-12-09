# Goldfish Review Report

**Target:** `/Users/pathara_p/github/kibitz/docs/design/kibitz-v0-spec.md` (full file, lines 1-107)

**Round:** 4 (Stage 7 Critic Review). Prior rounds fixed 18 + 22 + 18 findings, including reconciling a glance/cooldown mechanics contradiction and a Floating-icon/Brain-round-trip contradiction, both previously Blockers. This round audits whether those fixes held and whether anything new was introduced by them.

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` | completed |
| `egm-structural` | completed |
| `egm-style` | completed |

All three reviewers verified that the two Round 3 Blocker fixes (glance/cooldown mechanics; Floating-icon/Brain-round-trip) hold up on their own terms — no reviewer found the original contradiction resurfaced. However, both `egm-design` and `egm-style` independently converged on the same bullet — "Floating icon status indicator" (line 73) — as the site of new, distinct problems left behind by the Round 3 fix: `egm-design` on a content/semantic mismatch (Major #2, below) and `egm-style` on a terminology collision (Major #5, below). This convergence on location (not on the finding itself) is noted but both findings are kept, since they are substantively different issues. No finding was found to be a true duplicate across reviewers this round.

## Prioritized Findings (Blockers -> Major -> Nits)

No Blocker findings were reported by any reviewer this round.

### Open-mic/VAD Mode Lacks Allowlist-Scoping and Privacy Risk Disclosure - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Implementation Decisions, "Mic activation is a tri-state setting" (line 71); User Story 15 (line 49); Risks & Mitigations (lines 93-101)
* **Discrepancy Description**: The live/open-mic voice-activity-detection (VAD) mode is a continuously-listening audio mode, unlike the two hotkey-gated modes (double-tap/long-press Fn), which only capture audio on explicit user action. The spec never states whether this always-on listening is scoped to allowlisted-app focus (the way screen capture is, via the Shell-side gate) or runs unconditionally whenever enabled, and never addresses the privacy implications of ambient speech being transcribed, displayed, and sent onward while open-mic mode is active.
* **Rationale & Recommendation**: This is a standard-compliance gap under Risks & Limits — the Problem Statement's central premise is strict capture scoping ("I don't want a tool that watches everything... I want it strictly limited to the handful of apps and sites I use"), and Risks & Mitigations is otherwise careful about capture-adjacent edge cases (check-then-capture race, OS permission revocation, on-device STT). Add a risk entry stating whether open-mic VAD respects the allowlist focus-gate, and if not, an explicit accepted-risk statement analogous to the existing "Third-party provider data handling" entry.

### User Story 20 Still Describes the Floating Icon as Reflecting a "Glance Attempt" After the Round 3 Mechanism Rewrite - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** User Story 20 (line 54) vs. "Floating icon status indicator" (line 73)
* **Discrepancy Description**: User Story 20 says the status indicator reflects "the most recent glance attempt — allowed (and what app/site was captured) or blocked." The Implementation Decision rewritten to fix the Round 3 Blocker explicitly decouples the icon from actual Glances: it is driven by a UI-only gate check on every focus/URL change that "never triggers a capture" and runs independently of, and more frequently than, the randomized glance timer that produces real Glances. Nothing is "captured" by that check, and the icon's state reflects a real-time hypothetical ("would a capture be allowed right now"), not "the most recent glance attempt."
* **Rationale & Recommendation**: This is a residual wording mismatch left over from the exact Blocker Round 3 fixed: the Implementation Decision was corrected but User Story 20's "captured"/"glance attempt" phrasing was not updated to match. A fresh reader implementing from User Story 20 alone would wire the icon to actual Glance events (every 2-8 min) rather than the intended high-frequency focus-change check. Reword User Story 20 to something like "reflecting whether the currently focused app/site is allowed or blocked," dropping "captured"/"glance attempt" language, or cross-reference the Floating icon bullet explicitly.

### Core Shell<->Brain Glance-Trigger Handshake Message Is Unspecified - Severity: Major
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** "Floating icon status indicator" (line 73); "Capture gate" (line 66); Testing Decisions (lines 79-82); User Story 25 (line 59)
* **Discrepancy Description**: The spec names and partially schemas two secondary IPC messages (`settings_update`, `provider_status`) but never names or specifies the primary, highest-frequency data flow: how the randomized glance timer actually triggers a capture attempt and how the result (allowed+image vs. blocked) is communicated between Shell and Brain. Testing Decisions / User Story 25 imply the Brain's orchestration module owns the injected clock used to test "cooldown/interval behavior deterministically" — implying the Brain owns the randomized-interval timer — yet only the Shell can evaluate the allowlist gate and invoke the capture API (per the Capture gate bullet). The document never states whether the Brain's timer messages the Shell "attempt a glance now," and whether a blocked gate check replies with an explicit "blocked" status (so the Brain's pacing loop can reschedule) or the Shell simply does not respond.
* **Rationale & Recommendation**: This is a genuine gap in "Proposed Architecture: data flows" per the feature-spec-standard, and it sits directly adjacent to — and was left unaddressed by — the Round 3 floating-icon fix. Name the message(s) for this core handshake explicitly and state which side owns the timer.

### Cooldown-Clearing Sentence Pair Uses an Illogical "Otherwise" Connector - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Implementation Decisions, "Cadence defaults" bullet (line 70): "Any voice input received during cooldown clears it, regardless of outcome type. Cooldown otherwise lasts until either a reply is received or ~10 minutes of silence elapses."
* **Discrepancy Description**: This reads as two edits stacked rather than integrated. Sentence 1 states that a reply ends cooldown ("clears it"); sentence 2 restates the identical condition in different words ("a reply is received") plus the timeout. The connector "otherwise" implies sentence 2 describes an alternative/different scenario, but it is actually a general restatement that already subsumes sentence 1 — the logical relationship signaled by "otherwise" doesn't hold.
* **Rationale & Recommendation**: This is exactly the kind of leftover awkwardness that can result from patching the cooldown passage across rounds and will cause a careful reader to pause and re-derive the actual rule. Merge into one sentence, e.g.: "Cooldown lasts until either a reply is received — which clears it immediately, regardless of which outcome triggered it — or ~10 minutes of silence elapses." This is a redundancy/connector-logic issue, not a defensive-caveat/hedge, so no DROP/CALIBRATE/RELOCATE tag applies; fix in the same edit pass as any further touch to this bullet.

### "Gate Evaluation" Phrasing Collides with GLOSSARY.md's Controlled Vocabulary for Judge - Severity: Major
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Implementation Decisions, "Floating icon status indicator" bullet (line 73): "a lightweight, UI-only gate evaluation on every focused-app/URL change event" and "the randomized glance timer periodically runs its own gate evaluation"
* **Discrepancy Description**: GLOSSARY.md explicitly lists "Evaluate" as a term to avoid for **Judge** ("The brain's step... of asking the vision LLM whether anything is worth a comment" — avoid: Evaluate, classify), specifically to keep Judge's vocabulary unambiguous. This bullet reuses "evaluation" for an unrelated concept — the Shell-side allow/deny gate check — in a paragraph directly adjacent to Judge/glance terminology (it even clarifies "that capture is the Glance (per GLOSSARY.md)" one sentence later). A fresh reader relying on the glossary's controlled vocabulary could momentarily read "gate evaluation" as touching the Judge step rather than the allowlist check.
* **Rationale & Recommendation**: The spec already has the right word for this elsewhere — "The Shell reads the same YAML allowlist file directly and checks the match" (Capture gate bullet, line 66) — so there is no need for the synonym. Replace "gate evaluation" with "gate check" (or "allow/deny check") in both places in this bullet to stay inside the glossary's controlled vocabulary and match line 66's own phrasing. This vocabulary appears to have been introduced by the round of fixes that resolved the Brain-round-trip contradiction, not a pre-existing issue.

### "Two Faces" Metaphor Is a One-off Decorative Flourish - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Implementation Decisions, "Process split" bullet (line 65): "the floating icon + chat bubble + settings UI (two faces of GLOSSARY.md's single 'floating chat bubble UI' concept: an icon face carrying the status indicator, and a bubble face carrying transcript history)"
* **Discrepancy Description**: "Faces/face/face" repeated three times in one clause is a decorative metaphor that sits oddly against the document's otherwise dry, factual register (the rest of the doc just says "the icon," "the chat bubble," "icon's allowed/blocked display" — line 73). The metaphor is never reused anywhere else in the spec.
* **Rationale & Recommendation**: Reads as a one-off flourish introduced to patch the icon/bubble terminology-reconciliation gap, not pulling its weight as a recurring taxonomy term. Recommend plain phrasing: "two parts of GLOSSARY.md's single 'floating chat bubble UI' concept: an icon carrying the status indicator, and a bubble carrying transcript history."

### Inconsistent GLOSSARY.md Hyperlinking - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Lines 65, 66, 70 vs. lines 73, 106
* **Discrepancy Description**: GLOSSARY.md is referenced five times in the document but inconsistently formatted: three mentions are plain text with no hyperlink ("GLOSSARY.md's single 'floating chat bubble UI' concept" at line 65; "GLOSSARY.md's Brain entry" at line 66; "supersedes GLOSSARY.md's Cooldown definition" at line 70), while two are proper markdown links, `[GLOSSARY.md](../../GLOSSARY.md)` (lines 73, 106). By contrast, every ADR reference is consistently hyperlinked everywhere it's cited, with the sole correct exception of the not-yet-existing ADR 0004 (line 66).
* **Rationale & Recommendation**: This is a Link Compliance Gap per the standard's expected link-pattern consistency — the same referenced document should be linked the same way everywhere it's named, especially in a document that is otherwise rigorous about this for ADRs.

### ADR 0004 Follow-up Has No Tracking Issue Link - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** "Capture gate" (line 66)
* **Discrepancy Description**: The spec explicitly supersedes ADR 0001 and GLOSSARY.md's Brain-owned-allowlist framing "pending a formal update alongside a follow-up ADR (0004)," but no tracking issue/ticket is linked for that follow-up, unlike the rest of the document (which consistently links concrete GitHub issues #2-#11, #13, and numbered ADRs).
* **Rationale & Recommendation**: Link a tracking issue for ADR 0004 so the planned reconciliation isn't silently dropped.

### "Should Document" Is an Ambiguous Modal for the ADR 0004 Commitment - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** "Capture gate" bullet (line 66): "...both pending a formal update alongside a follow-up ADR (0004) that should document the revised ownership split..."
* **Discrepancy Description**: "Should document" is a soft modal, ambiguous between "is planned to" (descriptive) and "is required to" (prescriptive).
* **Rationale & Recommendation**: Minor calibration nit on word choice only — the surrounding sentence ("until that ADR exists, this spec is the authoritative statement...") is otherwise a well-scoped, legitimate governance caveat and should be kept. Recommend "is expected to document" or "will document," whichever is actually true, to remove the ambiguity.

### settings_update Message Has No Specified Failure Handling - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** "Cadence defaults" (line 70)
* **Discrepancy Description**: No failure-handling is specified for the `settings_update` message if the Brain is unreachable when the user changes a setting in the Shell UI (silent drop, no retry/ack implied).
* **Rationale & Recommendation**: Low severity for a single-user local-socket POC, but worth a one-line note for consistency with how carefully other cross-process failure modes are documented elsewhere in the spec.

### "Greenfield Repo" Meta-Commentary Is Non-Actionable Filler - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Testing Decisions, opening sentence (line 79): "...this is a greenfield repo, so there's no prior art to point to yet; these seams establish the convention going forward."
* **Discrepancy Description**: The "greenfield repo... no prior art" clause is self-referential meta-commentary that doesn't give the reader anything actionable — the sentence works the same without it.
* **Rationale & Recommendation**: Candidate for trimming as filler rather than a defensive caveat (no reachable operator decision here, so no DROP/CALIBRATE/RELOCATE tag needed — it's just wordiness). Suggested: "Test external behavior..., never internal call sequencing; these seams establish the convention going forward."

### Alternatives Considered Bullets Break the Document's Bold-Label Convention - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Alternatives Considered section, lines 84-91
* **Discrepancy Description**: Every other "list of discrete decision items" section in the document uses a consistent `**Bold Label:** rationale` bullet pattern — Implementation Decisions (lines 65-75), Testing Decisions (lines 81-82), Risks & Mitigations (lines 95-101). Alternatives Considered breaks this convention: all six bullets (lines 86-91) are plain, unlabeled prose with no leading bold label.
* **Rationale & Recommendation**: Formatting asymmetry across otherwise-parallel list sections — each alternative would scan at least as easily with a short bold label (e.g. "**Judge taxonomy:**", "**Transport:**") matching the template used everywhere else in the doc.

### Dangling Possessive and Redundant Restatement in Final Alternatives Bullet - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Alternatives Considered, last bullet (line 91): "...accepted the cost that a future Shell port must re-implement allowlist matching rather than reuse the portable Brain's (see Capture gate, above)."
* **Discrepancy Description**: "the portable Brain's" is a dangling possessive with no following noun — reads as a dropped word/edit artifact ("the portable Brain's [matching logic]"). Separately, this clause is a near-verbatim repeat of the trade-off already spelled out in full in the Capture gate bullet.
* **Rationale & Recommendation**: Since this bullet already cross-references Capture gate, either fix the grammar or trim to just the pointer, since the full rationale is already stated once.

### Provider Quota Backoff Ambiguous Against a Randomized-Range Glance Interval - Severity: Nit
* **Reviewer Lens:** `egm-design`
* **Affected Scope:** Risks & Mitigations, "Provider quota risk" (line 97)
* **Discrepancy Description**: "The Brain backs off by doubling the glance interval, capped at 30 minutes" is ambiguous given the glance interval is defined elsewhere as a randomized range (~2-8 minutes), not a single scalar.
* **Rationale & Recommendation**: Clarify whether both bounds of the range double, or a single sampled/current value doubles each backoff cycle.

### "Pinned Down Against" Is an Informal Collocation - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Risks & Mitigations, "Provider quota risk" (line 97): "Gemini Flash's free-tier rate limits are not independently pinned down against the stated cadence in this spec."
* **Discrepancy Description**: The caveat's substance is well-calibrated — it names the specific gap and ties to a concrete, named mitigation lever, so KEEP the claim as written. The only issue is word choice: "pinned down against" is an unusual, informal collocation.
* **Rationale & Recommendation**: "Verified against" or "checked against" would read more precisely without changing the calibration.

### "Lever to Pull" Idiom Inconsistent with the Document's Dry Register - Severity: Nit
* **Reviewer Lens:** `egm-style`
* **Affected Scope:** Risks & Mitigations, "Provider quota risk," final sentence (line 97): "Cadence numbers (Cadence defaults, above) are the first lever to pull if quota pressure shows up in practice."
* **Discrepancy Description**: "Lever to pull" is a colloquial business idiom, mildly inconsistent with the document's otherwise dry, factual register elsewhere.
* **Rationale & Recommendation**: Low severity; "the first setting to adjust" would read more consistently with the rest of the spec's vocabulary.

### Alternatives Considered and Risks & Mitigations Sit Far from Proposed Architecture (Low-Confidence) - Severity: Nit
* **Reviewer Lens:** `egm-structural`
* **Affected Scope:** Document-level section ordering (lines 29, 84, 93)
* **Discrepancy Description**: The standard's requirements list implies Alternatives Considered and Risks & Mitigations sit conceptually adjacent to Proposed Architecture. In this document, Solution & Proposed Architecture (line 29) is immediately followed by User Stories, Implementation Decisions, and Testing Decisions before Alternatives Considered (line 84) and Risks & Mitigations (line 93) finally appear near the end.
* **Rationale & Recommendation**: The standard does not mandate a specific order, and User-Stories-as-spine is a defensible organizing choice for this POC spec, so this is flagged only as a low-confidence symmetry observation, not a compliance violation — no action implied unless the author wants closer proximity between the architecture proposal and its alternatives/risks for a "fresh reader" scanning top-to-bottom.

## Severity Breakdown

* Blockers: 0
* Major: 5 (`egm-design` x3, `egm-style` x2)
* Nit: 12 (`egm-design` x3, `egm-structural` x3, `egm-style` x6)
